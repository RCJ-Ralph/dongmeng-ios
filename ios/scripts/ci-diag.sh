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
# 模拟器刚开机时辅助功能服务没起来，测试一条都没跑就会超时：先热一下，没跑起来就再来。
xcrun simctl launch "$BASE" com.apple.Preferences >/dev/null 2>&1; sleep 60; xcrun simctl terminate "$BASE" com.apple.Preferences 2>/dev/null || true
for round in 1 2 3; do
  rm -rf results/diag.xcresult
  xcodebuild test-without-building -retry-tests-on-failure -test-iterations 2 -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$BASE" \
  -derivedDataPath build $( [ "${LT_DIAG_TIMES:-8}" -gt 1 ] && echo "" ) "${only[@]}" -resultBundlePath results/diag.xcresult CODE_SIGNING_ALLOWED=NO > results/diag.log 2>&1
  code=$?
  grep -q "Test Case" results/diag.log && break
  echo "第 $round 次没跑起来"; sleep 30
done
mkdir -p results/shots; xcrun xcresulttool export attachments --path results/diag.xcresult --output-path results/shots --only-failures 2>&1 | tail -1; rm -rf results/diag.xcresult
touch results/stop; wait $w $w2
grep -E "Test Case.*(passed|failed)|error:|\*\* TEST" results/diag.log | cut -c1-220
for f in $(ls -t ~/Library/Logs/DiagnosticReports/LiveTrans-*.ips 2>/dev/null | head -2); do echo "##### $f"; python3 - "$f" <<'PY'
import json,sys
t=open(sys.argv[1]).read(); d=json.loads(t[t.index('\n'):])
print('exception',d.get('exception'),d.get('termination')); print('asi',d.get('asi'))
im=d['usedImages']
for th in d['threads']:
    if not th.get('triggered'): continue
    fr=th['frames']; print('frames',len(fr))
    for x in fr[:60]+fr[-25:]:
        print('  ',im[x['imageIndex']].get('name'),x.get('symbol','?')[:170],x.get('sourceFile',''),x.get('sourceLine',''))
PY
done
grep -E "idle notification" results/diag.log | head
for f in results/hang-*.txt; do [ -f "$f" ] || continue; echo "##### $f"; sed -n '1,260p' "$f" | cut -c1-260; done
exit $code
