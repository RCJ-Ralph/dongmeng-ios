#!/usr/bin/env bash
# 冷的时候点「删除」，每遍先关模拟器、清掉磁盘缓存；记主线程停多久、停在哪。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
k=0; [ "$PART" = project ] && T=testColdDeleteProject || T=testColdDeleteMenu
one() {
  xcrun simctl shutdown "$U" >/dev/null 2>&1; sudo -n purge && echo "$1 清了缓存"; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; sleep 60
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag-$1.log 2>&1 & l=$!
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$T CODE_SIGNING_ALLOWED=NO > results/ui-$1.log 2>&1
    grep -q "^Test Case.*started" results/ui-$1.log && break; echo "$1 第 $i 次没能开始"; done
  sleep 3; kill $l 2>/dev/null
  echo "==== $1 $(uptime | sed 's/.*load/load/')"; grep -E "^ASK|Test Case.*(passed|failed)|error: -" results/ui-$1.log | cut -c1-200
  sed 's/^[0-9-]* \([0-9:.]*\).*ASK/\1 ASK/' results/diag-$1.log | grep ASK | grep -vE '触摸 移动|焦点栈' | cut -c1-170 | awk '/ 栈 /{n++; if(n>26)next} !/ 栈 /{n=0} 1' | tail -120
}
for w in 1 2 3 4 5 6; do one $w; done
exit 0
