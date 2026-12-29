#!/usr/bin/env bash
# 自定义页左滑删卡：从手指按下的地方量以后，快甩过线要删，没过线不删；别的卡片操作照旧。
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
xcrun simctl spawn "$U" log stream --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "ASK "' > results/ask.log 2>&1 & L=$!
one() {
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$1 CODE_SIGNING_ALLOWED=NO > results/$2.log 2>&1
    grep -q "^Test Case.*started" results/$2.log && break; echo "$2 第 $i 次没能开始"; done
  echo "== $2 $(date -u +%T) $(uptime | sed 's/.*load/load/')"; grep -E "Test Case.*(passed|failed)|error: -" results/$2.log | cut -c1-300
  grep -q "^Test Case.*passed" results/$2.log || bad=1
}
for k in 1 2 3 4 5; do one testFastSwipeDeletesCard 过线-$k; one testFastSwipeShortOfLineKeepsCard 没过线-$k; done
one testFlickProbe 三种速度
one testCustomPage 自定义整页; one testCustomPageStopsAtTwelve 满十二张; one testAddWindowClosesWhenPulledPastHalf 添加窗口
sleep 2; kill $L 2>/dev/null; sed 's/^[0-9-]* \([0-9:.]*\).*ASK/\1 ASK/' results/ask.log | grep ASK
touch results/stop; wait $SHOTS
exit $bad
