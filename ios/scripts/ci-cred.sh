#!/usr/bin/env bash
# 用量页、统计页、选择方案页改写 Credits：新加的 5 条和这几页原来的测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
mkdir -p screenshots/.requests-0
# 测试要截图时丢一个请求文件，这里在沙箱外拍。没有它，测试会在截图那步等满 120 秒算没过。
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
bad=0
case "$PART" in
usage) T="testUsageShowsCreditsOfThisPeriod testUsagePlansKeyOpensPlans testPlansFollowTheServer testUsageFollowsTheRate testAccountCenterPages testUsageKeepsItsPlaceWhileLoading testUsageReachesTheCapsule" ;;
stats) T="testStatsFollowTheRate testStatsKeepOldWeekUntilTheNewOneArrives testStatsFlippingTwoWeeksDoesNotMix testStatsDropOldNumbersWhenTheWeekFails testStatsKeepOldHourScaleUntilTheNewDayArrives testStatsFlippingDaysOnlyCountsTheLast testStatsDropOldHourScaleWhenTheDayFails" ;;
esac
for t in $T; do
  for i in 1 2 3; do
    xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$t.mp4" > /dev/null 2>&1 & r=$!
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$t CODE_SIGNING_ALLOWED=NO > results/$t.log 2>&1
    kill -INT $r; wait $r
    grep -q "^Test Case.*started" results/$t.log && break; echo "$t 第 $i 次没能开始"; done
  echo "== $t"; grep -E "Test Case.*(passed|failed)|error: -" results/$t.log | cut -c1-300
  grep -q "^Test Case.*passed" results/$t.log || bad=1
done
touch results/stop; wait $SHOTS
exit $bad
