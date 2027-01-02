#!/usr/bin/env bash
# 核心包：先照原样跑全套，该有 960 条；再把单向的规则改坏跑全套，名单里的 27 条都要没过。
# 多没过的只许是单向自己的测试，每一条都打出来看；别的测试一条都不许跟着没过。
set -uo pipefail
mkdir -p results; bad=0; P=Packages/LiveTransCore
t() { swift test --package-path "$P" > "results/core-$1.log" 2>&1; }
names() { grep -aoE "Test Case '-\[[A-Za-z]+\.[A-Za-z0-9_]+ test[A-Za-z0-9_]*\]' $2" "results/core-$1.log" | sed -E "s/.*\.([A-Za-z0-9_]+) (test[A-Za-z0-9_]*)\].*/\1\/\2/" | sort -u; }
t good || bad=1
grep -aE "Test Case.*(passed|failed)|error:|Executed" results/core-good.log
n=$(names good passed | wc -l | tr -d ' '); f=$(names good failed | wc -l | tr -d ' ')
echo "== 好的：过了 $n 条，没过 $f 条，该有 960 条"; [ "$n" = 960 ] && [ "$f" = 0 ] || bad=1
scripts/ci-trial-break.sh core || { echo "== 没改坏，对照不算"; exit 1; }
git diff --stat -- "$P" || true
t bad && { echo "== 改坏了也全过，对照不成立"; bad=1; }
sort > results/want.txt <<'W'
SoloReadingTests/testOnlyTheOneBeingReadIsBright
SoloReadingTests/testArrowComesLateAndLeavesLater
SoloReadingTests/testGoesHomeEightSecondsAfterTheLastTouch
SoloReadingTests/testRailGrowsOutwards
SoloReadingTests/testShakingAtTheLineIsNotABuzz
SoloReadingTests/testLettingGoOnTheOtherSideIsFelt
SoloReadingTests/testDownIsDullerThanUp
SoloReadingTests/testSoloLetsTheBarGoALittleLater
SoloReadingTests/testStoppingWhileReadingWaitsForTheLatest
SoloStopsTests/testStopsNeverTurnBack
SoloStopsTests/testEveryStopReadsAsItself
SoloStopsTests/testReadingMovesOneWay
SoloStopsTests/testHeadIsUnknownUntilEverythingIsLaidOut
SoloSentenceTests/testJoinedStaysOneParagraph
SoloSentenceTests/testShrinkStartsAndEndsExactly
SoloSentenceTests/testCopiesStayTogether
SoloSentenceTests/testTranslationFollowsTheSource
SoloSentenceTests/testCurveMatchesTheBoard
SoloSentenceTests/testOldAndRewrittenLettersStayBright
SoloNoticeMotionTests/testHurriesAway
SoloNoticeMotionTests/testNoticePushesTheEarAway
HeadphoneCapsuleTests/testSoloGreyWaitsForTheEar
HeadphoneCapsuleTests/testSoloEarIsNeverLit
SlideFocusTests/testSoloKeysTrailTheBar
SlideFocusTests/testSoloKeysFollowTheFinger
SlideCarryTests/testLightFlickIsCarriedWhicheverWay
SlideCarryTests/testLightFlickTurnsWhileTheBarRests
W
names bad failed > results/got.txt
grep -aE "error:|Executed" results/core-bad.log | cut -c1-400 | sed 's/^/改坏以后：/' | head -150
m=$(names bad passed | wc -l | tr -d ' '); g=$(wc -l < results/got.txt | tr -d ' ')
echo "== 改坏以后：过了 $m 条，没过 $g 条，名单 27 条"
miss=$(comm -23 results/want.txt results/got.txt); more=$(comm -13 results/want.txt results/got.txt)
[ -z "$more" ] || echo "== 名单以外也没过的：$more"
far=$(printf '%s\n' "$more" | grep -vE '^(Solo[A-Za-z]*Tests/|$)' || true)
if [ -z "$miss" ] && [ -z "$far" ] && [ $((m + g)) = 960 ]; then echo "== 对照成立"; else echo "== 对照不成立：该没过却过了的 [$miss]，不相干的 [$far]"; bad=1; fi
exit $bad
