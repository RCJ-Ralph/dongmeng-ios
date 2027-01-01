#!/usr/bin/env bash
# 手机空间写满时录音（claude/late-line）：先编一次正式包；挂一个 48 MB 的小盘，写满以后已录的要能放、后面说的要存得下；
# 合成时点开旧的整段，合成好要换成新的；连带录音那几条老的。晚到的一句要回到屏幕上。再把这几处改回原来的样子重编，三条都要没过，而且原因要对。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "AudioRecorder|FullCheck|EchoCheck|TranslationController|FaceToFaceSession|LastSentence|LateCheck|RecordingTakes|RecordingPlayback|HistoryStore|RecordingRoom|CloudAPI|LostLink|AppModel" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许"
run() { # 名字 哪几条
  local name=$1 o=() t; shift; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1; local code=$?
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
  return $code
}
# InteractionTests 拍图靠脚本在旁边代拍，漏了它第一张就等满 120 秒（52920594901）。
q=screenshots/.requests-0; mkdir -p "$q"; rm -f "$q/stop"
( while [ ! -f "$q/stop" ]; do for req in "$q"/*.req; do [ -e "$req" ] || continue; name=$(basename "$req" .req)
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && { rm -f "$req"; touch "$q/${name}.done"; }
  done; sleep 0.15; done ) & shooter=$!
: > results/test.log; watch_hang results/test.log
I=InteractionTests; want=13; LATE=EchoCheckUITests/testALateSentenceComesBackToTheScreen; WHOLE=FreshWholeUITests/testUpdatedWholeReachesThePlayer; FULL=FullPhoneUITests/testWhatWasRecordedStillPlays
disk() { # 每次都用一个新的小盘
  hdiutil detach /tmp/LTFull -force > /dev/null 2>&1; rm -f full.dmg; mkdir -p /tmp/LTFull
  hdiutil create -size 48m -fs APFS -volname LTFull full.dmg > /dev/null && hdiutil attach full.dmg -mountpoint /tmp/LTFull > /dev/null || { bad=1; echo "== 小盘没挂上"; }
  df -m /tmp/LTFull | tail -1 | sed 's/^/== 小盘 /'
}
disk
run full $FULL EchoCheckUITests/testOneTalkIsOneRecord EchoCheckUITests/testTheLastSentenceIsWaitedFor EchoCheckUITests/testRecordingGoesOnWhileOffline \
  $I/testRecordingIsIndependentAndSaved $I/testNewTranslationInProjectSavesWhileRecording $I/testArchiveRecordingPlayback $I/testSoloMicrophoneAndRecording \
  $I/testRecordingTimeMovesIntoKeys DuoUITests/testRecordingGoesOnAcrossTheSwitch $WHOLE $LATE RowOpenUITests/testALateSwipeDoesNotDeleteTheJoinedRecording || bad=1
n=$(grep -cE "Test Case.*passed" results/test.log); cp results/test.log results/good.log
# 对照：不占地方、播放器不换新的、晚到的一句不补，和原来一样。三条都要没过。
scripts/ci-late-break.sh ui && b || { echo "== 没拿掉或者没编过，对照不算"; errors results/build.log; touch "$q/stop"; exit 1; }
disk
run bad $FULL $WHOLE $LATE && { bad=1; echo "== 改坏了也过了，对照不成立"; }
if grep -E "error: -.*testWhatWasRecordedStillPlays\]" results/test.log | grep -q "已录的都能放 错"; then echo "== 对照成立：不占地方，已录的放不了"; else bad=1; echo "== 对照不成立：没照预想没过"; fi
if grep -E "error: -.*testUpdatedWholeReachesThePlayer\]" results/test.log | grep -q "播放器里还是旧的那份"; then echo "== 对照成立：不换新的，播放器里还是旧的"; else bad=1; echo "== 对照不成立：整段那条没照预想没过"; fi
for w in "单向：晚到的回到屏幕上" "换语言：晚到的译文补上" "面对面：晚到的回到屏幕上"; do
  if grep -E "error: -.*testALateSentenceComesBackToTheScreen\]" results/test.log | grep -q "$w 错"; then echo "== 对照成立：不补，$w 错"; else bad=1; echo "== 对照不成立：${w} 没照预想没过"; fi
done
hdiutil detach /tmp/LTFull -force > /dev/null 2>&1
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^GLIDE|^PAGE|^SIGNUP|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$n" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
