#!/usr/bin/env bash
# 自定义页左滑删卡：同一段距离、三种速度，记下每个触点和松手时的位置。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl spawn "$U" log stream --style compact --predicate 'eventMessage CONTAINS "ASK "' > results/ask.log 2>&1 & l=$!
for k in 1 2; do for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testFlickProbe CODE_SIGNING_ALLOWED=NO > results/ui-$k.log 2>&1
  grep -q "^Test Case.*started" results/ui-$k.log && break; done; grep -E "Test Case.*(passed|failed)|error: -" results/ui-$k.log | cut -c1-200; done
sleep 2; kill $l 2>/dev/null
grep -o "ASK .*" results/ask.log
exit 0
