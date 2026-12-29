#!/usr/bin/env bash
# 预读字体前后各点一次「日语」，比主线程停多久。同一台机器，每遍先关模拟器、清掉磁盘缓存；两台机器先后顺序相反。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
if [ "$PART" = swipe ]; then
  xcrun simctl bootstatus "$U" -b >/dev/null
  for i in 1 2 3 4 5; do for old in YES NO; do export TEST_RUNNER_LTOLD=$old; [ $old = YES ] && n=旧-$i || n=新-$i
    xcrun simctl spawn "$U" log stream --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "ASK "' > results/ask-$n.log 2>&1 & l=$!
    for j in 1 2 3; do
      xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testFastSwipeDeletesCard CODE_SIGNING_ALLOWED=NO > results/ui-$n.log 2>&1
      grep -q "^Test Case.*started" results/ui-$n.log && break; echo "$n 第 $j 次没能开始"; done
    sleep 1; kill $l 2>/dev/null
    echo "== $n $(uptime | sed 's/.*load/load/')"; grep -E "Test Case.*(passed|failed)|error: -" results/ui-$n.log | cut -c1-220; grep -oE "卡片松手.*" results/ask-$n.log
  done; done
  exit 0
fi
case $PART in a) L="Old Warm New Old Warm New";; b) L="New Old Warm New Old Warm";; *) L="Warm New Old Warm New Old";; esac; k=0
one() {
  xcrun simctl shutdown "$U" >/dev/null 2>&1; sudo -n purge && echo "$1 清了缓存"; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; sleep 60
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag-$1.log 2>&1 & l=$!
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testCold${1%-*} CODE_SIGNING_ALLOWED=NO > results/ui-$1.log 2>&1
    grep -q "^Test Case.*started" results/ui-$1.log && break; echo "$1 第 $i 次没能开始"; done
  sleep 3; kill $l 2>/dev/null
  echo "==== $1 $(uptime | sed 's/.*load/load/')"; grep -E "^ASK|Test Case.*(passed|failed)|error: -" results/ui-$1.log | cut -c1-200
  sed 's/^[0-9-]* \([0-9:.]*\).*ASK/\1 ASK/' results/diag-$1.log | grep ASK | grep -vE " 栈 |线程 |取主|触摸 移动|通知|焦点" | cut -c1-160
}
for w in $L; do k=$((k+1)); one $w-$k; done
exit 0
