#!/usr/bin/env bash
# 存档日历的几条毛病：old 换回改之前的三个文件，new 是改好的。old 应该不过，new 应该全过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots/.requests-0 results
if [ "$PART" = old ]; then cp scripts/old/ArchiveMonthView.swift.txt App/History/ArchiveMonthView.swift; cp scripts/old/ArchiveView.swift.txt App/History/ArchiveView.swift; cp scripts/old/PageSwipe.swift.txt App/Views/PageSwipe.swift; cp scripts/old/ArchiveYearView.swift.txt App/History/ArchiveYearView.swift; fi
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
T="BatchTests/testMonthsScrollAndZoomWithYear InteractionTests/testYearsScrollUpAndDown BatchTests/testYearSwipesLeaveTheMonthAlone BatchTests/testSwipingRecordsKeepsTheMonth BatchTests/testScrollingRightAfterATurnKeepsTitleAndDays"
[ "$PART" = new ] && T="$T BatchTests/testNowLineLateAtNight BatchTests/testArchivePictures BatchTests/testGreetingSitsInTheMiddle BatchTests/testCustomOpensFullScreen BatchTests/testSettingsPagesAreFullScreen InteractionTests/testArchiveYearView InteractionTests/testBackFromMenuRecordLandsOnItsDay InteractionTests/testHistorySearchDetailAndUndoDelete InteractionTests/testLongSentenceRestsAtItsEnd InteractionTests/testCloudFullKeepsSaving InteractionTests/testUnsavedPairCanBeSavedFromHome InteractionTests/testSwipingMonthsDoesNotPickADay InteractionTests/testSwipingYearsDoesNotOpenAMonth"
[ "$PART" = fix ] && T="BatchTests/testPagesFromMenuGoBackToMenu ProbeTests/testDragOnAPlainList BatchTests/testVoiceTapPicksThenOpensTheDay BatchTests/testOnlyTheShownMonthIsReadable BatchTests/testFlingingMonthsStopsOnTheTitlesMonth BatchTests/testStayingOpenPastNewYear BatchTests/testComingBackFromAnotherMonthsDay BatchTests/testZoomLinesUpHalfway BatchTests/testMonthsScrollAndZoomWithYear InteractionTests/testYearsScrollUpAndDown InteractionTests/testSwipingMonthsDoesNotPickADay BatchTests/testSwipingRecordsKeepsTheMonth BatchTests/testScrollingRightAfterATurnKeepsTitleAndDays BatchTests/testYearSwipesLeaveTheMonthAlone InteractionTests/testArchiveMonthBackToToday InteractionTests/testArchiveMonthListsSelectedDay InteractionTests/testArchiveMonthDayAndRecord InteractionTests/testUnsavedPairCanBeSavedFromHome"
bad=0
for t in $T; do n=${t#*/}
  for i in 1 2 3; do
    xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$n.mp4" > /dev/null 2>&1 & r=$!
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/$t CODE_SIGNING_ALLOWED=NO > results/$n.log 2>&1
    kill -INT $r; wait $r
    grep -q "^Test Case.*started" results/$n.log && break; echo "$n 第 $i 次没能开始"; done
  grep -hE "Test Case.*(passed|failed)|error: -|^TRACE" results/$n.log | cut -c1-900
  grep -q "^Test Case.*passed" results/$n.log || bad=1
done
touch results/stop; wait $SHOTS
exit $bad
