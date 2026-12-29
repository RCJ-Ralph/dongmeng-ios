#!/usr/bin/env bash
# 点菜单键没反应：同一条反复跑，App 自己记收没收到这一下。只取证，不判过不过。busy 那份另外占住处理器。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag.log 2>&1 & l=$!
( while :; do echo "$(date -u +%T) $(uptime | sed 's/.*averages: //')"; sleep 20; done > results/load.txt ) & w=$!
# 测试真跑起来了再占处理器：一开头就占，测试工具自己起不来（2026-12-29 遇到过）。
if [ "$PART" = busy ]; then
  ( until grep -q "^Test Case.*started" results/ui.log 2>/dev/null; do sleep 2; done
    for i in 1 2 3; do yes > /dev/null & done
    while [ ! -f results/tapdone ]; do sleep 2; done; kill $(jobs -p) ) 2>/dev/null &
fi
for i in 1 2 3 4; do
  rm -rf results/tap.xcresult
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/TapTests/testMenuKey -test-iterations 70 -resultBundlePath results/tap.xcresult CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1
  grep -q "^Test Case.*started" results/ui.log && break
  echo "第 $i 次没能开始"; cp results/ui.log results/ui-nostart-$i.log
done
touch results/tapdone; sleep 4; kill $l $w 2>/dev/null
echo "过 $(grep -cE "Test Case.*passed" results/ui.log)"; grep -E "Test Case.*failed|error: -" results/ui.log | cut -c1-260
xcrun xcresulttool export attachments --path results/tap.xcresult --output-path results/attachments --only-failures > /dev/null 2>&1; rm -rf results/tap.xcresult
echo "按下 $(grep -c '触摸 按下' results/diag.log) 松手 $(grep -c '触摸 松手' results/diag.log) 取消 $(grep -c '触摸 取消' results/diag.log) 动作 $(grep -c '菜单键动作' results/diag.log)"
awk 'NR%6==1' results/load.txt | tr '\n' ' '
exit 0
