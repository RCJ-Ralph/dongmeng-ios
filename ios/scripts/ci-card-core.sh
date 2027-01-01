#!/usr/bin/env bash
# 核心包：先照原样跑全套，该有 847 条；再把规则改坏跑全套，该没过的 1 条一条不多一条不少，别的 846 条照样过。
set -uo pipefail
mkdir -p results; bad=0; P=Packages/LiveTransCore
t() { swift test --package-path "$P" > "results/core-$1.log" 2>&1; }
names() { grep -aoE "Test Case '-\[[A-Za-z]+\.[A-Za-z0-9_]+ test[A-Za-z0-9_]*\]' $2" "results/core-$1.log" | sed -E "s/.*\.([A-Za-z0-9_]+) (test[A-Za-z0-9_]*)\].*/\1\/\2/" | sort; }
t good || bad=1
grep -aE "Test Case.*(passed|failed)|error:|Executed" results/core-good.log
n=$(names good passed | sort -u | wc -l | tr -d ' '); f=$(names good failed | wc -l | tr -d ' ')
echo "== 好的：过了 $n 条，没过 $f 条，该有 847 条"; [ "$n" = 847 ] && [ "$f" = 0 ] || bad=1
scripts/ci-card-break.sh core || { echo "== 没拿掉，对照不算"; exit 1; }
git diff --stat -- "$P" || true
t bad && { echo "== 拿掉修正也全过，对照不成立"; bad=1; }
sort > results/want.txt <<'W'
TouchGapTests/testATapAfterALostReleaseIsBroken
W
names bad failed | sort -u > results/got.txt
grep -aE "error:|Executed" results/core-bad.log | cut -c1-400 | sed 's/^/拿掉修正：/' | head -120
m=$(names bad passed | sort -u | wc -l | tr -d ' ')
echo "== 拿掉修正：过了 $m 条，没过 $(wc -l < results/got.txt | tr -d ' ') 条，该没过 1 条、过 846 条"
if diff results/want.txt results/got.txt && [ "$m" = 846 ]; then echo "== 对照成立：该没过的正好没过"; else echo "== 对照不成立"; bad=1; fi
exit $bad
