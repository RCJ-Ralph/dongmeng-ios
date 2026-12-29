#!/usr/bin/env bash
# 2026-12-28 晚上真机反馈的几条：BatchTests，换模式那条录像；mine 再跑改过的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
# 测试里的截图由外面拍（和 ci-uitest.sh 一样）
Q=screenshots/.requests-0; mkdir -p $Q
( while [ ! -f $Q/stop ]; do for q in $Q/*.req; do [ -f "$q" ] || continue; n=$(basename "$q" .req); rm -f "$q"
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1; touch "$Q/$n.done"; done; sleep 0.1; done ) &
snap=$!
O=(); case "$PART" in
new) T=(BatchTests MenuBackTests);;
more) T=(DialTests RingTests);;
mine) for n in HistorySearchDetailAndUndoDelete YearsScrollUpAndDown SwipingYearsDoesNotOpenAMonth ArchiveYearView ArchiveMonthBackToToday ArchiveMonthListsSelectedDay ArchiveMonthDayAndRecord SwipingMonthsDoesNotPickADay BackFromMenuRecordLandsOnItsDay SavedNoticeWaitsUnderPages SearchMonthFollowsTheSameDayAgain CleanUpOpensArchiveHomeAfterARecord DoubleTappingBackLeavesOnePageInArchive; do T+=(InteractionTests/test$n); done;;
*) T=(DialTests); for n in CustomPage CustomPageStopsAtTwelve SwapExchangesLanguagesWhenOpenAndClosed DraggingLetterRingOpensDial SwitchingBackHalfway CardCapsulesOnHome ArchiveFromMenuKeepsGreeting LongGreetingStaysCenteredAndDialOpens MenuListsOngoing ProjectsBrowseDeleteAndCreate DoubleTappingBackLeavesOnePageInProjects; do T+=(InteractionTests/test$n); done;;
esac
for t in "${T[@]}"; do O+=("-only-testing:LiveTransUITests/$t"); done
for i in 1 2 3; do
  [ "$PART" = new ] && { xcrun simctl io "$U" recordVideo --codec=h264 --force screenshots/batch.mp4 > /dev/null 2>&1 & r=$!; }
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; s=$?
  [ "$PART" = new ] && { kill -INT $r; wait $r; }
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-340
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
touch $Q/stop; wait $snap; rm -rf $Q results/*.xcresult
exit $s
