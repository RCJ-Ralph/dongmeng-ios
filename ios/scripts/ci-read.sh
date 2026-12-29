#!/usr/bin/env bash
# 别的月不读：page = 写在整页上（原来的），cell = 写在每个日期格上，none = 都不写（对照，旁白那条应该不过）。同一台机器各编一份，各跑同样两条。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
M=App/History/ArchiveMonthView.swift; V=App/History/ArchiveView.swift
cp $M /tmp/M; cp $V /tmp/V
xcrun simctl bootstatus "$U" -b >/dev/null
for k in cell page none; do
  cp /tmp/M $M; cp /tmp/V $V
  if [ $k != cell ]; then
    sed -i '' '/^        .accessibilityHidden(!tag.isEmpty)$/d' $V; ! grep -q 'accessibilityHidden(!tag.isEmpty)' $V || { echo 没改到; exit 1; }
  fi
  if [ $k = page ]; then
    python3 - $M <<'PY'
import sys
p=sys.argv[1]; t=open(p,encoding='utf-8').read(); a='value: tape.top(key, row: row, gap: gap))\n'
assert t.count(a)==1; open(p,'w',encoding='utf-8').write(t.replace(a,a+'                            .accessibilityHidden(key != current)\n'))
PY
  fi
  echo "== $k  整页 $(grep -c 'accessibilityHidden(key != current)' $M)，每格 $(grep -c 'accessibilityHidden(!tag.isEmpty)' $V)"
  xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build-$k.log 2>&1 || { grep "error:" results/build-$k.log | sort -u | head; exit 1; }
  for t in BatchTests/testOnlyTheShownMonthIsReadable InteractionTests/testSwipingMonthsDoesNotPickADay; do
    for i in 1 2 3; do
      xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:LiveTransUITests/$t" CODE_SIGNING_ALLOWED=NO > results/$k-${t#*/}.log 2>&1; s=$?
      grep -q "^Test Case.*started" results/$k-${t#*/}.log && break; echo "第 $i 次没能开始"
    done
    grep -hE "Test Case.*(passed|failed)|error: -" results/$k-${t#*/}.log | cut -c1-420
    [ $k = cell ] && [ $s != 0 ] && bad=1
  done
done
exit $bad
