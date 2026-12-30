#!/usr/bin/env bash
# 快甩一张卡没删掉（52775633971）：两份 App 各跑一遍。旧 = 把「按住和滑动可以一起认」那半句拿掉，应当没过，而且记录里看得到「拿起」；新 = 现在的写法，都要过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Views/Custom/CardDeck.swift; T=LiveTransUITests; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$1" CODE_SIGNING_ALLOWED=NO > "results/build-$1.log" 2>&1; }
b new || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b new; } || { grep "error:" results/build-new.log | sort -u | head -40; exit 1; }
echo "== 新的编译过了"
cp $F results/deck.good; perl -pi -e 's/ \|\| \(gesture as\? CardSwipe\)\?\.hold === other//' $F
cmp -s $F results/deck.good && { echo "没改回旧的，比不出来"; exit 1; }
diff results/deck.good $F; b old || { grep "error:" results/build-old.log | sort -u | head; exit 1; }
cp results/deck.good $F; echo "== 旧的编译过了"
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; : > results/test.log; watch_hang results/test.log
t() { local l=$1 k=$2; shift 2
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$k" "$@" CODE_SIGNING_ALLOWED=NO 2>&1 | tee "results/$l.log" >> results/test.log; echo "== $l"
  grep -hE "^DECK|^EDGE 点开|Test Case.*(passed|failed)|error: -" "results/$l.log" | cut -c1-1200; }
busy="-only-testing:$T/CardTapUITests/testFastSwipeDeletesWhileThePhoneIsBusy"
t old old "$busy"
t new new "$busy" "-only-testing:$T/CardTapUITests/testHoldingThenDraggingSidewaysKeepsTheCard" "-only-testing:$T/EdgeDoorUITests/testNewTranslationLeavesTheSameWay" "-only-testing:$T/EdgeDoorUITests/testBackKeyLeavesToTheRight"
t many new -test-iterations 5 "-only-testing:$T/InteractionTests/testFastSwipeDeletesCard" "-only-testing:$T/InteractionTests/testFastSwipeShortOfLineKeepsCard"
watch_end
n() { grep -cE "Test Case.*passed" "results/$1.log"; }
[ "$(n old)" = 0 ] && grep "error: -.*甩掉" results/old.log | grep -q "拿起" && echo "旧的：没过，记录里有「拿起」，原因对得上" || { echo "旧的没有照预想没过，原因要重查"; bad=1; }
echo "新的过了 $(n new) 条，要 4 条；重复跑过了 $(n many) 次，要 10 次"
[ "$(n new)" = 4 ] && [ "$(n many)" = 10 ] || bad=1
exit $bad
