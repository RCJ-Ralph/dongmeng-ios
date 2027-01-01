#!/usr/bin/env bash
# 核心包：先照原样跑全套，该有 837 条；再把规则改坏跑全套，该没过的 22 条一条不多一条不少，别的 822 条照样过。
set -uo pipefail
mkdir -p results; bad=0; P=Packages/LiveTransCore
t() { swift test --package-path "$P" > "results/core-$1.log" 2>&1; }
names() { grep -aoE "Test Case '-\[[A-Za-z]+\.[A-Za-z0-9_]+ test[A-Za-z0-9_]*\]' $2" "results/core-$1.log" | sed -E "s/.*\.([A-Za-z0-9_]+) (test[A-Za-z0-9_]*)\].*/\1\/\2/" | sort; }
t good || bad=1
grep -aE "Test Case.*(passed|failed)|error:|Executed" results/core-good.log
n=$(names good passed | sort -u | wc -l | tr -d ' '); f=$(names good failed | wc -l | tr -d ' ')
echo "== 好的：过了 $n 条，没过 $f 条，该有 837 条"; [ "$n" = 837 ] && [ "$f" = 0 ] || bad=1
# 听课一小时每一步多久：用正式编法（优化打开）量，只打印不判快慢。
LT_SCALE=100,500,2000 swift test -c release -Xswiftc -enable-testing --package-path "$P" --filter HistoryScaleTests/testAnHourOfListening > results/scale.log 2>&1 || { bad=1; echo "== 量的那遍没过"; }
grep -aE "^SCALE|error:|Test Case.*(passed|failed)" results/scale.log
k=$(grep -ac "^SCALE.*听课" results/scale.log); echo "== 听课量到 $k 行，该有 9 行"; [ "$k" = 9 ] || bad=1
scripts/ci-search-break.sh core || { echo "== 没拿掉，对照不算"; exit 1; }
git diff --stat -- "$P" || true
t bad && { echo "== 拿掉修正也全过，对照不成立"; bad=1; }
sort > results/want.txt <<'W'
AccountSwitchSyncTests/testAnExpiredPushIsNotSentAgainAsTheNextPerson
AccountSwitchSyncTests/testNothingIsSentAfterTheNextPersonSignsIn
AccountSwitchSyncTests/testTheNextPersonCannotSyncTheOldRecords
AccountSwitchSyncTests/testAPageThatArrivesAfterTheSwitchIsDropped
AccountSwitchSyncTests/testSwitchingHalfwayStopsTheRest
AccountSwitchSyncTests/testSigningOutOthersIsNotSentAsTheNextPerson
AccountSwitchSyncTests/testSigningOutOthersStopsWhenTheSecondTryIsLate
AccountSwitchSyncTests/testDeletingLateDoesNotSignOutTheNextPerson
AccountSwitchSyncTests/testCardsAreNotSavedForTheNextPerson
AccountSwitchSyncTests/testTheNextPersonCannotSyncTheOldCards
AccountSwitchSyncTests/testPurchasesAreNotSentForTheNextPerson
AccountSwitchSyncTests/testWhoAmIIsDroppedAfterTheSwitch
SameDayTests/testFlyingWestKeepsTheDay
SameDayTests/testADayWithoutMidnight
HistoryLibraryTests/testSearchHitDoesNotCutAWordOrANumber
HistorySearchTests/testFindsExactlyWhatItUsedTo
HistorySearchTests/testAStoppedSearchGivesNothing
HistorySearchTests/testOnlyTheLastWordShows
HistorySearchTests/testNothingChangesUntilItIsDone
HistorySearchTests/testClearingGoesBackAtOnce
HistorySearchTests/testNewRecordsDoNotStartItOver
HistorySearchTests/testRecordsThatAreGoneDoNotShow
W
names bad failed | sort -u > results/got.txt
grep -aE "error:|Executed" results/core-bad.log | cut -c1-400 | sed 's/^/拿掉修正：/' | head -120
m=$(names bad passed | sort -u | wc -l | tr -d ' ')
echo "== 拿掉修正：过了 $m 条，没过 $(wc -l < results/got.txt | tr -d ' ') 条，该没过 22 条、过 822 条"
if diff results/want.txt results/got.txt && [ "$m" = 815 ]; then echo "== 对照成立：该没过的正好没过"; else echo "== 对照不成立"; bad=1; fi
exit $bad
