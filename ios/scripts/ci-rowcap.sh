#!/usr/bin/env bash
# 收紧过的点开项目那几条跑两遍，通知中心那条跑三遍，talk 没过的三条跑两遍，都要全过。再用故意写坏的一份（等主线程稳下来才滑）跑忙的那条，它必须没过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Design/SwipeBack.swift
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$1" CODE_SIGNING_ALLOWED=NO > "results/build-$1.log" 2>&1; }
b new || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b new; } || { grep "error:" results/build-new.log | sort -u | head -40; exit 1; }
cp $F results/SwipeBack.now; cp scripts/row-bad/SwipeBack.swift $F
b bad || { grep "error:" results/build-bad.log | sort -u | head -40; exit 1; }
cp results/SwipeBack.now $F
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
Q=screenshots/.requests-0; mkdir -p $Q; n=0
( while [ ! -f $Q/stop ]; do for q in $Q/*.req; do [ -f "$q" ] || continue; m=$(basename "$q" .req); rm -f "$q"; n=$((n + 1))
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$m" >/dev/null 2>&1; cp "screenshots/$m" "screenshots/$n-$m" 2>/dev/null; touch "$Q/$m.done"; done; sleep 0.1; done ) & snap=$!
T=LiveTransUITests; R=$T/RowOpenUITests; A=$T/InteractionTests/testLockedTalkSurvivesNotificationCenter
t() { local v=$1 l=$2; shift 2
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$v" "$@" CODE_SIGNING_ALLOWED=NO > "results/$l.log" 2>&1; echo "== $l 退出 $?"
  grep -hE "AWAY|EDGE debug.row|EDGE .*(松手到|忙了)|Test Case.*(passed|failed)|error: -" "results/$l.log" | cut -c1-900; }
t new row1 "-only-testing:$R"
t new away -test-iterations 3 "-only-testing:$A"
t new ear -test-iterations 2 "-only-testing:$T/ContinueRecordUITests/testDetailKeyMakesRoomForTheCapsule" "-only-testing:$T/HeadphoneUITests/testNewTranslationGoesBackToTheUsual" "-only-testing:$T/HeadphoneUITests/testQuietSpeakerIsMentioned"
t new row2 "-only-testing:$R"
t bad bad "-only-testing:$R/testSlidesWhenThePhoneIsBusy"
touch $Q/stop; wait $snap; bad=0
for l in row1:9 away:3 ear:6 row2:9; do c=$(grep -cE "Test Case.*passed" "results/${l%:*}.log"); echo "${l%:*} 过了 ${c} 条，要 ${l#*:} 条"; [ "$c" = "${l#*:}" ] || bad=1; done
grep -qE "Test Case.*testSlidesWhenThePhoneIsBusy\]' failed" results/bad.log && grep -q "盖上来马上滑" results/bad.log || { echo "写坏的那份没被上限拦下：这条测试管不住"; bad=1; }
exit $bad
