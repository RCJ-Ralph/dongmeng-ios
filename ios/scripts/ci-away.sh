#!/usr/bin/env bash
# 只查一条：拉通知中心时系统到底怎么报。同一条连跑 3 遍，过几次算几次，不「跑到过为止」。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
Q=screenshots/.requests-0; mkdir -p $Q; n=0
( while [ ! -f $Q/stop ]; do for q in $Q/*.req; do [ -f "$q" ] || continue; m=$(basename "$q" .req); rm -f "$q"; n=$((n + 1))
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$m" >/dev/null 2>&1; cp "screenshots/$m" "screenshots/$n-$m" 2>/dev/null; touch "$Q/$m.done"; done; sleep 0.1; done ) & snap=$!
watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -test-iterations 3 -only-testing:LiveTransUITests/InteractionTests/testLockedTalkSurvivesNotificationCenter CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; s=$?
grep -hE "AWAY|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-900
watch_end; touch $Q/stop; wait $snap
exit $s
