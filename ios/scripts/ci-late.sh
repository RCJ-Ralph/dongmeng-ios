#!/usr/bin/env bash
# 重档手感、语言卡和状态胶囊点按。late：核心包 + 新测试 + 短频快；old：手感、菜单、转盘的老测试；talk：中线（平常大小）和碰到标志键、底栏、胶囊的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; core=0
if [ "$PART" = late ] || [ "$PART" = mail ] || [ "$PART" = switch ]; then swift test --package-path Packages/LiveTransCore > results/core.log 2>&1; core=$?; else : > results/core.log; fi
grep -E "error:|Test Case.*failed|Executed" results/core.log | sort -u | cut -c1-300 | head -40
grep -E "Test Case.*(SwitchLoss|FreshTokens).*passed" results/core.log
# 录像关掉，和整轮一样。
[ "$PART" = switch ] || [ "$PART" = mic ] || [ "$PART" = dot ] || [ "$PART" = voice ] || [ "$PART" = ring ] && perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
grep -E "warning:.*(Duo|Flip|KeyStage|MainView|FaceToFaceSession|Capsule|Notice|Hand)" results/build.log | sort -u | head -20
xcrun simctl bootstatus "$U" -b >/dev/null
O=()
only() { O+=("-only-testing:LiveTransUITests/$1"); }
case "$PART" in
  hide) only EmailArrivalUITests ;;
  late) only CardTapUITests; only DuoUITests; only KeyTapUITests ;;
  door) only EdgeDoorUITests; only MenuBackTests; for t in ProjectsBrowseDeleteAndCreate NewTranslationInProjectAsksWhileRecording LeftoverLinesStayOutOfTheNextProject; do only "InteractionTests/test$t"; done ;;
  old) only HandUITests; only MenuPushTests; only RingTests ;;
  talk) only MidlineUITests
       for t in FaceToFaceLockTalk FaceToFaceTurnTaking FaceToFaceUpperMicrophoneRelease FaceToFacePanelExpandsAndCollapses FaceToFaceRoundTrip FaceToFaceMicrophonesAreAlwaysThere NoticeAndCardsShareTheRow BrandKeyFansOut SwitchingWithKeysOpen FocusFromZoomKey RecordingTimeMovesIntoKeys HoldAndPushEntersFocus NoticeInFocus FaceToFaceLockedTalkEndsWhenQuiet MenuOpensWhileDialIsOpen; do only "InteractionTests/test$t"; done ;;
  mail) only EmailArrivalUITests; for t in LoginPageAndEmail LoginPageKeepsMovingAfterQuickReturn SigningOutShowsLoginPage ReloginKeepsUnsavedFaceLines ReloginKeepsUnsavedSoloLines EmailLoginReturnKeyMovesToPassword; do only "InteractionTests/test$t"; done ;;
  switch) only SwitchAccountUITests; only EmailArrivalUITests
       for t in LoginPageAndEmail LoginPageKeepsMovingAfterQuickReturn SigningOutShowsLoginPage ReloginKeepsUnsavedFaceLines ReloginKeepsUnsavedSoloLines EmailLoginReturnKeyMovesToPassword SignOutWarnsAboutUnsyncedText SignOutCountsLinesStillOnScreen LeftoverLinesStayOutOfTheNextProject; do only "InteractionTests/test$t"; done ;;
  mic) for t in testLeftHand testSlidingChangesWhoTalks testSlidingCountsWhenThePhoneIsBusy testLockingCountsWhenThePhoneIsBusy; do only "DuoUITests/$t"; done
       only KeyTapUITests/testPushCountsWhenThePhoneIsBusy; only KeyTapUITests/testTapCountsWhenThePhoneIsBusy; only CardTapUITests/testNoticeCircleOpensWhenThePhoneIsBusy
       only InteractionTests/testFaceToFaceLockTalk; only InteractionTests/testHoldAndPushEntersFocus; O+=(-test-iterations 3) ;;
  dot) only CardTapUITests/testNoticeCircleOpensWhenThePhoneIsBusy; O+=(-test-iterations 10) ;;
  voice) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || true; only SoloVoiceUITests; O+=(-test-iterations 5) ;;
  ring) only DialTests; O+=(-test-iterations 3) ;;
  fix) for t in DeletedCardDoesNotComeBack UnsavedPairCanBeSavedFromHome CustomPage FastSwipeDeletesCard CardCapsulesOnHome NoticeAndCardsShareTheRow UsageKeepsItsPlaceWhileLoading UsageShowsCreditsOfThisPeriod UsageFollowsTheRate StatsFollowTheRate StatsKeepOldWeekUntilTheNewOneArrives StatsFlippingTwoWeeksDoesNotMix StatsDropOldNumbersWhenTheWeekFails StatsKeepOldHourScaleUntilTheNewDayArrives StatsFlippingDaysOnlyCountsTheLast StatsDropOldHourScaleWhenTheDayFails MenuListsOngoing MenuSearchFiltersList FaceToFaceTurnTaking FaceToFaceRoundTrip GreetingRemainsAfterClosingMenu; do only "InteractionTests/test$t"; done ;;
esac
# 老测试的 save() 靠脚本在沙箱外截图
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
for i in 1 2 3; do
  r=; [ "$PART" = switch ] || [ "$PART" = mic ] || [ "$PART" = dot ] || [ "$PART" = voice ] || [ "$PART" = ring ] || { xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$PART.mp4" > /dev/null 2>&1 & r=$!; }
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  [ -n "$r" ] && { kill -INT $r; wait $r; }
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^LAND|^NOTICE|^PROBE|^ARRIVE|^HAND|^EDGE|^ECHO|^VOICE|Test Case.*(passed|failed)|error: -|Executed" results/test.log | awk '/^EDGE/{print;next}{print substr($0,1,700)}'
[ "$PART" = mic ] && { cat "$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/Documents/mic.txt" | sed "s/^/MIC /" || true; }
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
if [ "$PART" = mail ]; then
  xcrun simctl status_bar "$U" override --time 9:41
  for s in email email-at-150 email-at-400 email-at-800 email-at-1100 email-at-1500 email-at-2000; do
    xcrun simctl terminate "$U" "$(plutil -extract CFBundleIdentifier raw build/Build/Products/Debug-iphonesimulator/LiveTrans.app/Info.plist)" 2>/dev/null
    xcrun simctl launch "$U" "$(plutil -extract CFBundleIdentifier raw build/Build/Products/Debug-iphonesimulator/LiveTrans.app/Info.plist)" -LTScreen "$s" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN > /dev/null; sleep 12
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$s.png" > /dev/null 2>&1; echo "截图 $s"
  done
fi
touch results/stop; wait $SHOTS; rm -f results/stop
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
