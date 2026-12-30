#!/usr/bin/env bash
# 点返回的几种收法、存档搜索的叉：只量，打印出来。点开项目那 9 条跑两遍，都要过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build-new CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
T=LiveTransUITests
t() { local l=$1; shift
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build-new "$@" CODE_SIGNING_ALLOWED=NO > "results/$l.log" 2>&1; echo "== $l 退出 $?"
  grep -hE "WAY|EDGE debug.row|EDGE .*(松手到|忙了)|Test Case.*(passed|failed)|error: -" "results/$l.log" | cut -c1-900; }
t keys "-only-testing:$T/KeyWays"
t row1 "-only-testing:$T/RowOpenUITests"
t row2 "-only-testing:$T/RowOpenUITests"
bad=0
for l in row1:9 row2:9; do c=$(grep -cE "Test Case.*passed" "results/${l%:*}.log"); echo "${l%:*} 过了 ${c} 条，要 ${l#*:} 条"; [ "$c" = "${l#*:}" ] || bad=1; done
grep -q "WAY" results/keys.log || { echo "没量到"; bad=1; }
exit $bad
