#!/usr/bin/env bash
# 诊断：反复跑一条界面测试，App 占满 CPU 停不下来时抓主线程在做什么。只在诊断分支上。
set -uo pipefail
if [ -n "${LT_DIAG_CORE:-}" ]; then (cd Packages/LiveTransCore && swift test 2>&1 | grep -E "error:|failed|Executed|recorded an issue|Test run with" | head -40); fi
BASE=$(cat .sim-udid); mkdir -p results screenshots
xcrun simctl boot "$BASE" 2>/dev/null || true
xcrun simctl bootstatus "$BASE" -b >/dev/null
xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$BASE" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO | tail -2
only=(); for t in $LT_DIAG_TESTS; do only+=("-only-testing:LiveTransUITests/InteractionTests/$t"); done
( hot=0; n=0
  while [ ! -f results/stop ]; do
    pid=$(pgrep -f 'LiveTrans.app/LiveTrans' | head -1)
    cpu=$(ps -o %cpu= -p "${pid:-0}" 2>/dev/null | cut -d. -f1 | tr -d ' ')
    if [ "${cpu:-0}" -gt 60 ]; then hot=$((hot + 1)); else hot=0; fi
    if [ "$hot" -ge 4 ] && [ "$n" -lt 4 ]; then
      n=$((n + 1)); echo "=== 占满 $cpu%"; sample "$pid" 2 -file "results/hang-$n.txt" >/dev/null 2>&1; hot=0
    fi
    sleep 1.5
  done ) &
w=$!
( while [ ! -f results/stop ]; do
    for req in screenshots/.requests-0/*.req; do
      [ -e "$req" ] || continue
      name=$(basename "$req" .req)
      xcrun simctl io "$BASE" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && rm -f "$req" && touch "screenshots/.requests-0/$name.done"
    done
    sleep 0.2
  done ) &
w2=$!
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$BASE" \
  -derivedDataPath build -test-iterations "${LT_DIAG_TIMES:-8}" "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/diag.log 2>&1
code=$?
touch results/stop; wait $w $w2
grep -E "Test Case.*(passed|failed)|error:|\*\* TEST" results/diag.log | cut -c1-220
grep -E "idle notification" results/diag.log | head
for f in results/hang-*.txt; do [ -f "$f" ] || continue; echo "##### $f"; sed -n '1,260p' "$f" | cut -c1-260; done
exit $code
