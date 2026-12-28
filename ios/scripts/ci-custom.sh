#!/usr/bin/env bash
# 2026-12-28 晚上真机反馈的几条：BatchTests，换模式那条录像；mine 再跑改过的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
O=(); if [ "$PART" = new ]; then T=(BatchTests); else
  T=(InteractionTests/testHistorySearchDetailAndUndoDelete InteractionTests/testYearsScrollUpAndDown InteractionTests/testSwipingYearsDoesNotOpenAMonth InteractionTests/testArchiveYearView InteractionTests/testArchiveMonthBackToToday InteractionTests/testCustomPage InteractionTests/testCustomPageStopsAtTwelve InteractionTests/testSwapExchangesLanguagesWhenOpenAndClosed InteractionTests/testDraggingLetterRingOpensDial InteractionTests/testSwitchingBackHalfway InteractionTests/testCardCapsulesOnHome DialTests)
fi
for t in "${T[@]}"; do O+=("-only-testing:LiveTransUITests/$t"); done
for i in 1 2 3; do
  [ "$PART" = new ] && { xcrun simctl io "$U" recordVideo --codec=h264 --force screenshots/batch.mp4 > /dev/null 2>&1 & r=$!; }
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; s=$?
  [ "$PART" = new ] && { kill -INT $r; wait $r; }
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-340
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
rm -rf results/*.xcresult
exit $s
