#!/usr/bin/env bash
# 第七批（claude/batch-seven）。seven：放录音、回到面对面、连点删除，和碰到这几处的老测试；上一轮没过的那条找键的测试也在里面重跑。
# sevenbad：两处修正改回原样再编，要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = seven ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = sevenbad ]; then
  scripts/ci-seven-break.sh || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch|RecordingPlayback|ReplayCheck" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in seven|sevenbad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
I=InteractionTests; want=0
E=EchoCheckUITests
case "$PART" in
seven) want=9; run seven $E/testPlayingARecordingAndGoingBack $E/testTheFirstPressOpensTheMicrophoneAtOnce $E/testBothSidesTalkingBackToBack $E/testLateSpeechAfterACallIsDropped \
  RowOpenUITests/testALateSwipeDoesNotDeleteTheJoinedRecording RowOpenUITests/testALateSwipeOnARowIsNotATap FreshWholeUITests \
  $I/testHistorySearchDetailAndUndoDelete $I/testArchiveRecordingPlayback || bad=1;;
sevenbad) run sevenbad $E/testPlayingARecordingAndGoingBack && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$3"; }; }
  why testPlayingARecordingAndGoingBack "放着录音回来，话筒没被关掉 错" "不改的话，刚开的话筒被一起关掉"
  why testPlayingARecordingAndGoingBack "连点两下删除：还没真删 错" "不改的话，第二下就当真删了"
  why testPlayingARecordingAndGoingBack "撤销以后还在 错" "不改的话，撤销是空的"
  for n in 放得出来 来电话就停在原处 再点接着放 拔耳机就停 拖到最右停在头上 到头了再点从头来 停下就把声音还回去 不撤销就真删; do
    grep -qE "^ECHO 放录音 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条"; };;
*) echo "没有这一份：$PART"; bad=1;;
esac
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^GLIDE|^PAGE|^SIGNUP|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
