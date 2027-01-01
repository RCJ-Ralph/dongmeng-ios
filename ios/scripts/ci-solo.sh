#!/usr/bin/env bash
# 单向滑动专注（claude/solo-slide）。build 只编译，测试版和正式包各一次；focus 新写的 14 条；look 单向字幕原来的；notice 提醒胶囊；
# ears 耳机小圆、胶囊上的键；record 录音、旁白、菜单、转盘；hand 震动；face 面对面守门：单向改了共用的那几个文件，面对面的结果不能变；
# bad 对照：拿掉 App 里用到规则的几行，新测试要没过；shots 每种状态截图。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = build ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。两次都编完再一起看错在哪。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } && echo "== 测试版编译过了" || { bad=1; echo "== 测试版没编过"; errors results/build.log; }
  r && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
  grep -h "warning:" results/build.log | sed "s#$PWD/##" | grep -E "Solo|SplitRoll|KeyStage|NoticeCapsule|BarRest" | sort -u | head -40
  exit $bad
fi
if [ "$PART" = bad ]; then scripts/ci-solo-break.sh ui || { echo "== 没拿掉，对照不算"; exit 1; }; git diff --stat -- App || true; fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Solo|SplitRoll|KeyStage|FaceToFace|NoticeCapsule" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
if [ "$PART" = shots ]; then
  APP=build/Build/Products/Debug-iphonesimulator/LiveTrans.app
  RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])")
  ready() { xcrun simctl install "$1" "$APP"; xcrun simctl status_bar "$1" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3; }
  n=0
  shot() { # 手机 图名 哪一屏 画好以后再等几秒 别的参数
    local u=$1 name=$2 screen=$3 rest=$4 d; shift 4
    xcrun simctl terminate "$u" com.livetrans.ios 2>/dev/null
    d="$(xcrun simctl get_app_container "$u" com.livetrans.ios data)/tmp/drawn"; rm -f "$d"
    xcrun simctl launch "$u" com.livetrans.ios -LTScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN -LTDrawn "$@" >/dev/null
    for _ in $(seq 1 200); do [ -f "$d" ] && break; sleep 0.2; done
    [ -f "$d" ] || { echo "$name 一直没画出来"; bad=1; return; }
    sleep "$rest"
    xcrun simctl io "$u" screenshot --type=png --mask=ignored "screenshots/$name.png" >/dev/null 2>&1 && { n=$((n + 1)); echo "截图 $name"; } || { echo "$name 没拍成"; bad=1; }
  }
  all() { # 手机 前缀
    local u=$1 p=$2
    shot "$u" "${p}latest" solo-lines-24 4; shot "$u" "${p}few" solo-lines-3 4; shot "$u" "${p}back5" solo-lines-24-at5 4
    shot "$u" "${p}oldest" solo-lines-24-at23 4; shot "$u" "${p}lowered" solo-lines-24-focus 4; shot "$u" "${p}lowered-back5" solo-lines-24-at5-focus 4
    shot "$u" "${p}dial" solo-lines-7-dial 4; shot "$u" "${p}long" solo-lines-7-long 4; shot "$u" "${p}longpast" solo-lines-7-longpast-at2 4
    shot "$u" "${p}say" solo-lines-7-say 4; shot "$u" "${p}wait" solo-lines-7-wait 4; shot "$u" "${p}rec" solo-lines-7-rec 4; shot "$u" "${p}hour" solo-lines-7-rec-hour 4
    shot "$u" "${p}notice" solo-lines-7-offline 2 -LTNoticeIdle 60; shot "$u" "${p}notice-long" solo-lines-7-timeout 2 -LTNoticeIdle 60
    shot "$u" "${p}ear" solo-lines-7 6 -LTEars YES; shot "$u" "${p}ear-notice" solo-lines-7-offline 8 -LTEars YES -LTNoticeIdle 60
    shot "$u" "${p}ear-notice-long" solo-lines-7-timeout 8 -LTEars YES -LTNoticeIdle 60; shot "$u" "${p}ear-notice-round" solo-lines-7-offline 16 -LTEars YES -LTNoticeIdle 4
  }
  ready "$U"; all "$U" ""
  for l in en zh ar th; do shot "$U" "words-$l" solo-lines-3-words 4 -LTLanguage "$l"; done
  shot "$U" menu side-menu-solo 4
  xcrun simctl shutdown "$U" || true
  # 375 宽的屏：胶囊放得下放不下、圆键和字幕的位置。
  v=$(xcrun simctl create solo-se "iPhone SE (3rd generation)" "$RT") || { echo "没有 SE"; exit 1; }
  xcrun simctl boot "$v"; xcrun simctl bootstatus "$v" -b >/dev/null; quiet
  ready "$v"; all "$v" "se-"
  echo "== 拍了 $n 张，该有 43 张"; [ "$n" = 43 ] || bad=1
  watch_end; exit $bad
fi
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
I=InteractionTests; F=SoloFocusUITests; want=0
case "$PART" in
focus) want=14; run focus SoloFocusUITests || bad=1;;
look) want=11; run look $I/testSoloMicrophoneAndRecording $I/testSoloPositionBar $I/testSoloNewSentenceWhileLookingBack $I/testSoloNewSentenceUnderFinger \
  $I/testSoloNewSentenceWhileScrubbing $I/testSoloFocus $I/testFlickingSubtitlesNeverHangs $I/testLongSentenceStaysWhereTheFingerStopped \
  $I/testLongSentenceRestsAtItsEnd $I/testLastSentenceRestsInTheSamePlace BatchTests/testGreetingSitsInTheMiddle || bad=1;;
notice) want=19; run notice $I/testNoticeCapsule $I/testNoticesTakeTurns $I/testMicrophoneNoticeStepsAside $I/testNoticeBendsWithDial $I/testNoticeAndCardsShareTheRow \
  $I/testMicrophonesDimWhenPermissionIsOff $I/testUsageReachesTheCapsule $I/testCloudFullKeepsSaving $I/testUnsavedPairCanBeSavedFromHome \
  $I/testDeletedCardDoesNotComeBack $I/testBuyingClearsExpiredPlan $I/testBuyingKeepsOtherFailures $I/testUsedUpNoticeExplains \
  $I/testSavedNoticeWaitsUnderPages $I/testCleanUpOpensArchiveHomeAfterARecord $I/testNoticeKeysGoWhereTheySay $I/testSoloCapsuleAtTheEdge \
  $I/testNoticeInFocus $I/testCardsFollowTheMode || bad=1;;
ears) want=20; run ears HeadphoneUITests DuoUITests/testSoloIsUntouched CardTapUITests || bad=1;;
record) want=25; run record $I/testRecordingIsIndependentAndSaved $I/testRecordingTimeMovesIntoKeys $I/testEndingSavesEveryLineOnce \
  $I/testGreetingRemainsAfterMicrophoneDenial $I/testMenuListsOngoing $I/testMenuOpensFromEveryState $I/testMenuOpensWhileDialIsOpen \
  $I/testMenuKeyTakesTapsJustOutside $I/testMenuKeyClosesMenu $I/testDragOnDialChangesSelection $I/testSwitchingBackHalfway \
  $I/testSwitchingWithKeysOpen $I/testLanguagesStayPutWhileTranslating ContinueRecordUITests SoloVoiceUITests \
  MidlineUITests/testVoiceOverAdjusts || bad=1;;
hand) want=19; run hand HandUITests || bad=1;;
face) want=19; run face SlideBarUITests SlideFocusUITests SlideFlickUITests $I/testFaceToFaceNewSentenceWhileLookingBack $I/testFaceToFacePositionBarsAreIndependent \
  $I/testFocusBySliding DuoUITests/testSwitchingThereAndBack || bad=1;;
bad) run bad $F/testListeningLowersTheBar $F/testDownKeyGoesToTheLatest $F/testGoesHomeByItself $F/testBreaksStayWhenShrinking \
  $F/testReadingStaysPutWhenNewOnesCome $F/testSpokenModeKeepsTheBar HandUITests/testSoloSlidingIsFelt HeadphoneUITests/testSoloEarStaysLeftOfTheNotice \
  $F/testDownKeyGoesOneWay $F/testFastFlickInALongSentenceStopsWhereItGlides && { bad=1; echo "== 拿掉规则也全过"; }
  # 往回看时放大、到点照旧样子滑这两处会和上面的互相搅，先还原，单独换、单独编。
  git checkout -- App && scripts/ci-solo-break.sh size && b || { echo "== 第二次没编过"; errors results/build.log; bad=1; }
  run bad2 $F/testLookingBackNeverResizes $F/testGoesHomeToTheNewestOfMany && { bad=1; echo "== 第二次也全过"; }
  failed() { # 哪条 为什么
    grep -qE "Test Case.*${1#*/}\]' failed" results/test.log && grep -E "error: -.*${1#*/}\]" results/test.log | grep -qE "$2" && echo "== 对照 ${1#*/}：没过，原因对" || { bad=1; echo "== 对照 ${1#*/}：没照预想没过"; }
  }
  failed $F/testListeningLowersTheBar "停下来就回来"
  failed $F/testDownKeyGoesToTheLatest 'not equal to \("12'
  failed $F/testGoesHomeByItself "到点自己回去"
  failed $F/testBreaksStayWhenShrinking "行数要一样"
  failed $F/testReadingStaysPutWhenNewOnesCome "正在看的不能动|XCTAssertEqual failed"
  failed $F/testSpokenModeKeepsTheBar "开着旁白不自己沉"
  failed HandUITests/testSoloSlidingIsFelt 'not equal to \("\["barDown"\]"'
  failed HeadphoneUITests/testSoloEarStaysLeftOfTheNotice "耳机在胶囊左边"
  failed $F/testDownKeyGoesOneWay "字就画在哪|走过去再退回来"
  failed $F/testFastFlickInALongSentenceStopsWhereItGlides '单向往旧 172，单向往新 72，面对面往旧 150，面对面往新 100'
  failed $F/testGoesHomeToTheNewestOfMany "回去停在最新一句|还在最新一句"
  failed $F/testLookingBackNeverResizes "往回看的是小字|换到的也是小字|XCTAssertEqual failed";;
*) echo "没有这一份：$PART"; bad=1;;
esac
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^SLIDE|^看的那句|^滚动位置|^松手|^叫它滑|^问停在哪|^ECHO|^GLIDE|^PAGE|^SIGNUP|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$PART" = bad ] || [ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
