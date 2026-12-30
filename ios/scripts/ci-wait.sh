#!/usr/bin/env bash
# 点开项目：现在的跑三遍都要过；故意写坏的（每次松手干等 1.5 秒）必须没过，而且是被「最快的一次」拦下的。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Design/RowOpen.swift
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$1" CODE_SIGNING_ALLOWED=NO > "results/build-$1.log" 2>&1; }
b new || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b new; } || { grep "error:" results/build-new.log | sort -u | head -40; exit 1; }
cp $F results/RowOpen.now; cp scripts/row-wait/RowOpen.swift $F
b bad || { grep "error:" results/build-bad.log | sort -u | head -40; exit 1; }
cp results/RowOpen.now $F
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
t() { local v=$1 l=$2; shift 2
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$v" "$@" "-only-testing:LiveTransUITests/RowOpenUITests/testProjectSlidesInOnRelease" CODE_SIGNING_ALLOWED=NO > "results/$l.log" 2>&1; echo "== $l 退出 $?"
  grep -hE "EDGE debug.row|EDGE .*松手到|Test Case.*(passed|failed)|error: -" "results/$l.log" | cut -c1-900; }
t bad bad
t new new -test-iterations 3
bad=0; c=$(grep -cE "Test Case.*passed" results/new.log); echo "现在的过了 ${c} 遍，要 3 遍"; [ "$c" = 3 ] || bad=1
grep -qE "Test Case.*testProjectSlidesInOnRelease\]' failed" results/bad.log && grep -q "error: -.*最快的一次" results/bad.log || { echo "写坏的那份没被最快的一次拦下：这条测试管不住"; bad=1; }
[ "$(grep -c 'error: -.*自己不到 1 秒' results/bad.log)" = 0 ] && echo "写坏的那份，只数自己算的那条照过：说明这两条都要有"
exit $bad
