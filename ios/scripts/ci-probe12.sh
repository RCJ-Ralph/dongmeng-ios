#!/usr/bin/env bash
# 量三件事：光标闪的时候重画几次；滑行途中来新句子，惯性断没断；新加的两条界面测试改前改后。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/probe.log 2>&1 & l=$!
for t in testSoloNewSentenceUnderFinger testSoloNewSentenceWhileScrubbing testProbeBlinkOld testProbeBlinkNew testProbeFlickOffset testProbeFlickBounds; do
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$t CODE_SIGNING_ALLOWED=NO > results/ui-$t.log 2>&1
    grep -q "^Test Case.*started" results/ui-$t.log && break; echo "$t 第 $i 次没能开始"; done
  echo "== $t"; grep -E "Test Case.*(passed|failed)|error: -" results/ui-$t.log | cut -c1-260
done
sleep 3; kill $l 2>/dev/null
grep -o "ASK .*" results/probe.log | cut -c1-900 | head -80
exit 0
