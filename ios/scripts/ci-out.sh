#!/usr/bin/env bash
# 预读字体前后各点一次「日语」，比主线程停多久。同一台机器，每遍先关模拟器、清掉磁盘缓存；两台机器先后顺序相反。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
  xcrun simctl bootstatus "$U" -b >/dev/null
  for i in 1 2 3 4 5; do for old in YES NO; do export TEST_RUNNER_LTOLD=$old; [ $old = YES ] && n=旧-$i || n=新-$i
    xcrun simctl spawn "$U" log stream --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "ASK "' > results/ask-$n.log 2>&1 & l=$!
    for j in 1 2 3; do
      xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testSignOutFades CODE_SIGNING_ALLOWED=NO > results/ui-$n.log 2>&1
      grep -q "^Test Case.*started" results/ui-$n.log && break; echo "$n 第 $j 次没能开始"; done
    sleep 1; kill $l 2>/dev/null
    xcrun simctl io "$U" screenshot --type=png screenshots/$n.png >/dev/null 2>&1
    echo "== $n $(uptime | sed 's/.*load/load/')"; grep -E "Test Case.*(passed|failed)|error: -" results/ui-$n.log | cut -c1-220; grep -oE "[0-9:.]+ .*(退出 旧|淡 ).*" results/ask-$n.log
  done; done
exit 0
