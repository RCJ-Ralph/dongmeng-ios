#!/usr/bin/env bash
# 第九批（claude/batch-nine）。echo：真开话筒那些检查，全部。signup：注册页甲，全部。pages：旁白念什么、点「通过邮箱继续」之后的记录、账户用量统计翻译卡存档这几页的老测试；正式包编译。
# ninebad：这一批的修正改回原样再编，六条要没过，而且原因要对，同一条里别的检查照样对。blankbad：只拿掉「翻完一句都没有就收」，那一条要没过，只差这一处。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = pages ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = ninebad ]; then
  scripts/ci-nine-break.sh ui || { echo "== 没拿掉，对照不算"; exit 1; }
fi
if [ "$PART" = blankbad ]; then
  scripts/ci-nine-break.sh blank || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch|EmailSignUp|PairCard|CardArt|Keyboard|LoginField|ReplayCheck|LateCheck|HistoryView|SubtitleTranscript|BlankCheck|EchoCheck|MainView|LiveTransApp" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in echo|ninebad|blankbad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
I=InteractionTests; E=EchoCheckUITests; want=0
case "$PART" in
echo) want=25; L=(); for t in $(grep -oE "func test[A-Za-z]+" UITests/EchoCheckUITests.swift | cut -c6- | grep -v testHowOftenTheEngineStops); do L+=("$E/$t"); done
  run echo "${L[@]}" || bad=1;;
signup) want=24; run signup SignUpUITests || bad=1;;
pages) want=16; P=LoginPageProbe2UITests; run pages SpokenUITests $P/testSlowPressIsCaught $P/testSlowKeyboardIsSeen $I/testAccountCenterPages $I/testPlansFollowTheServer $I/testUsageKeepsItsPlaceWhileLoading \
  $I/testStatsKeepOldWeekUntilTheNewOneArrives $I/testStatsFollowTheRate $I/testCloudFullKeepsSaving $I/testCustomPage $I/testCustomPageStopsAtTwelve \
  $I/testDeletedCardDoesNotComeBack $I/testCardCapsulesOnHome $I/testSearchDictationExplainsMissingPermission $I/testArchiveSearch || bad=1;;
ninebad) W=SignUpUITests/testWrongCodeWhileResending
  run ninebad $E/testALateSentenceComesBackToTheScreen $E/testBothSidesTalkingBackToBack $E/testPlayingARecordingAndGoingBack $E/testOneStuckAnswerDoesNotHoldTheRest $W SpokenUITests \
    && { bad=1; echo "== 改回原样也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$3"; }; }
  why testALateSentenceComesBackToTheScreen "单向：关了马上又开，两句都存 错" "不改的话，关了马上又开，存档里只剩一句"
  why testBothSidesTalkingBackToBack "说得很轻：还没出字也不算没说过 错" "不改的话，说得很轻就停录音，那句被收掉"
  why testPlayingARecordingAndGoingBack "说着搜索词回来，话筒没被关掉 错" "不改的话，说着搜索词回来，话筒被关掉"
  why testOneStuckAnswerDoesNotHoldTheRest "晚到的名单不把它放回来 错" "不改的话，退出的设备又回来"
  why testOneStuckAnswerDoesNotHoldTheRest "先问后到的名单不要 错" "不改的话，旧名单盖掉新的"
  why testOneStuckAnswerDoesNotHoldTheRest "清了缓存再成为默认，海报还在 错" "不改的话，清了缓存海报就没了"
  why testOneStuckAnswerDoesNotHoldTheRest "换了方向，海报跟着换 错" "不改的话，换了方向还是旧海报"
  why testWrongCodeWhileResending "格子空出来了" "不改的话，六格占着"
  why testPicturesAreNotReadAsFileNames "旁白会念出图片的文件名" "不改的话，旁白念图片的文件名"
  # 箭头改之前到底念不念，没有证据，只量不判。
  grep -E "^SPOKEN (统计|用量)" results/test.log | sed 's/^/== 量：改回原样时 /' || true
  grep -qE "testArrowsAreNotRead\]' failed" results/test.log && echo "== 量：箭头改之前会念" || echo "== 量：箭头改之前就不念，那一处等于没毛病"
  # 同一条里和这几处无关的检查，照样要对。
  for n in 单向：点回来先有翻好的 存档：三句都在 放得出来 连点两下删除：还没真删 半截的清掉了 退出的设备马上不见 海报出来了; do
    grep -E "^ECHO " results/test.log | grep -q "$n 对" || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  f=$(grep -E "Test Case.*failed" results/test.log | grep -cv testArrowsAreNotRead)
  [ "$f" = 6 ] || { bad=1; echo "== 对照不成立：该没过 6 条，实际 $f 条"; }
  [ "$(grep -E "Test Case.*passed" results/test.log | grep -cv testArrowsAreNotRead)" = 0 ] || { bad=1; echo "== 对照不成立：有该没过的过了"; }
  want=$(grep -cE "Test Case.*testArrowsAreNotRead.*passed" results/test.log);;
blankbad) run blankbad $E/testStoppingARecordingWithNothingHeard && { bad=1; echo "== 改回原样也过了，对照不成立"; }
  l=$(grep -E "^ECHO 停录音 查完了" results/test.log | tail -1)
  for n in 没说过：停录音就收掉 说得很轻：还在翻就先不收 翻出来了：对话接着 又开口了：正说着不收 又开口了：说完也不收 没翻成：提示还在; do
    case "$l" in *"$n 对"*) ;; *) bad=1; echo "== 对照里别的也变了：$n";; esac; done
  case "$l" in *"翻完一句都没有：照样收掉 错"*) echo "== 对照成立：不改的话，翻完一句都没有，停在空的面对面里";; *) bad=1; echo "== 对照不成立：空的面对面";; esac
  f=$(grep -cE "Test Case.*failed" results/test.log); [ "$f" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条，实际 $f 条"; };;
*) echo "没有这一份：$PART"; bad=1;;
esac
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^GLIDE|^PAGE|^SIGNUP|^SPOKEN|^LATE|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
f=$(awk '/Test Case .* started/{t=$0} /^PAGE 备用 工具说点不到/ && t !~ /LoginPageProbe2UITests/{n++} END{print n+0}' results/test.log)
[ "$f" = 0 ] || { bad=1; echo "== 没点过头的手指判法用到了 $f 次，这一份先不算过，等 Ralph 定" >> results/summary.txt; }
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
