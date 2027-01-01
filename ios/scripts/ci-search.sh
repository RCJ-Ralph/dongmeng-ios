#!/usr/bin/env bash
# 第六批（claude/long-talk）。day：用量几页开着过零点、换时区，统计和用量、存档搜索、面对面按话筒。talk：真开话筒那些检查，里面有两边挨着说、各种语言的行高。
# search：存档搜索在后台搜，和碰到搜索页的老测试。
# longbad：先拿掉四处修正、让没搜完就说没有找到，再编，八条都要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = day ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = longbad ]; then
  scripts/ci-search-break.sh ui || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in talk|longbad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
case "$PART" in
day) want=20; run day ZoneUITests ComeBackUITests $I/testUsageKeepsItsPlaceWhileLoading $I/testUsageShowsCreditsOfThisPeriod $I/testUsageFollowsTheRate $I/testStatsFollowTheRate \
  $I/testUsagePlansKeyOpensPlans $I/testStatsKeepOldWeekUntilTheNewOneArrives $I/testStatsFlippingTwoWeeksDoesNotMix $I/testStatsDropOldNumbersWhenTheWeekFails \
  $I/testStatsKeepOldHourScaleUntilTheNewDayArrives $I/testStatsFlippingDaysOnlyCountsTheLast $I/testStatsDropOldHourScaleWhenTheDayFails \
  $I/testFaceToFaceLockTalk $I/testFaceToFaceTurnTaking $I/testFaceToFaceUpperMicrophoneRelease || bad=1;;
talk) want=23; L=(); for t in $(grep -oE "func test[A-Za-z]+" UITests/EchoCheckUITests.swift | cut -c6- | grep -v testHowOftenTheEngineStops); do L+=("EchoCheckUITests/$t"); done
  run talk "${L[@]}" || bad=1;;
search) want=10; run search ArchiveSearchUITests $I/testArchiveSearch $I/testHistorySearchDetailAndUndoDelete $I/testSearchMonthFollowsTheSameDayAgain \
  $I/testSearchDictationExplainsMissingPermission KeyboardUITests/testSearchClosesWithTheKeyboard RowOpenUITests/testALateSwipeOnARowIsNotATap BatchTests/testArchivePictures || bad=1;;
longbad) run longbad ZoneUITests ArchiveSearchUITests EchoCheckUITests/testBothSidesTalkingBackToBack && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$1"; }; }
  why testStatsPageMovesToTheNewToday "等不到：统计页换到新的今天" "不改的话，统计页还停在昨天"
  why testStatsOpenedAfterwardsStartFromTheNewToday "用量页一直开着，换了日子再点进统计" "不改的话，再点进统计还是旧的今天"
  why testAPickedDayStaysThatDay "换了时区变成" "不改的话，在看的那天变成了别的"
  why testThisWeekStaysThisWeek "换了时区变成" "不改的话，本周对不上"
  why testBothSidesTalkingBackToBack "没翻成：停下来就提示 错" "不改的话，没翻成的提示一闪就没了"
  why testTheMonthStaysUntilTheSearchIsDone "没搜完：月历还在" "没搜完就先说没有找到，抓得到"
  why testClearingGoesBackAtOnce "没搜完：留着上一次的" "没搜完就把上一次的拿掉，抓得到"
  why testADeletedRecordIsGoneAtOnce "等不到：删掉后回到搜索页" "删了一条就整页空掉，抓得到"
  [ "$(grep -cE "Test Case.*passed" results/test.log)" = 0 ] && [ "$(grep -cE "Test Case.*failed" results/test.log)" = 8 ] || { bad=1; echo "== 对照不成立：该 8 条都没过"; };;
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
