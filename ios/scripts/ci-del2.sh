#!/usr/bin/env bash
# 冷的时候点「删除」，每遍先关模拟器、清掉磁盘缓存；记主线程停多久、停在哪。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
one() {
  [ "$3" = cold ] && { xcrun simctl shutdown "$U" >/dev/null 2>&1; sudo -n purge; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; sleep 60; }
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag-$1.log 2>&1 & l=$!
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$2 CODE_SIGNING_ALLOWED=NO > results/ui-$1.log 2>&1
    grep -q "^Test Case.*started" results/ui-$1.log && break; echo "$1 第 $i 次没能开始"; done
  sleep 3; kill $l 2>/dev/null
  echo "==== $1 $(uptime | sed 's/.*load/load/')"; grep -E "^ASK|Test Case.*(passed|failed)|error: -" results/ui-$1.log | cut -c1-200
  grep -oE "ASK .*(主线程停了|预备文字|触摸 (按下|松手)).*" results/diag-$1.log | cut -c1-120
}
if [ "$PART" = project ]; then
  xcrun simctl bootstatus "$U" -b >/dev/null
  for w in 1 2 3 4; do one off-$w testColdDeleteOff cold; one on-$w testColdDeleteOn cold; done
else
  xcrun simctl bootstatus "$U" -b >/dev/null
  one hold-1 testHoldTenTimes warm; one hold-2 testHoldTenTimes warm; one hold-3 testHoldTenTimes cold
  for k in $(seq $(( $(sysctl -n hw.ncpu) * 2 ))); do yes > /dev/null & done
  one hold-4 testHoldTenTimes warm
  killall yes
fi
exit 0
