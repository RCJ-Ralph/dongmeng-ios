#!/usr/bin/env bash
# 核心包照常全跑，该有 804 条；再用正式编法（优化打开）按几千到几万句量存档每一步的时间，只打印不判。
set -uo pipefail
mkdir -p results; bad=0; P=Packages/LiveTransCore
swift test --package-path "$P" > results/core.log 2>&1 || bad=1
grep -aE "Test Case.*(passed|failed)|error:|Executed" results/core.log
n=$(grep -acE "Test Case.*' passed" results/core.log); echo "== 过了 $n 条，该有 804 条"; [ "$n" = 804 ] || bad=1
sysctl -n machdep.cpu.brand_string
LT_SCALE=1000,5000,20000,50000 swift test -c release -Xswiftc -enable-testing --package-path "$P" --filter HistoryScaleTests > results/scale.log 2>&1 || { bad=1; echo "== 量的那遍没过"; }
grep -aE "^SCALE|error:|Test Case.*(passed|failed)" results/scale.log
m=$(grep -ac "^SCALE" results/scale.log); echo "== 量到 $m 行，该有 48 行"; [ "$m" = 48 ] || bad=1
exit $bad
