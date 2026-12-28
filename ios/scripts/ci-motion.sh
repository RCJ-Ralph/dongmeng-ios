#!/usr/bin/env bash
# 动作停在半路的那几帧，和画板同一刻并排比；另一台机器跑相关的界面测试。
set -uo pipefail
U=$(cat .sim-udid); B=$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER: .*' project.yml | head -1 | cut -d' ' -f2); mkdir -p screenshots results
FAST=(); [ "$PART" = cpu ] && FAST=(SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule)
build() { xcodebuild $([ "$PART" = cpu ] && echo build || echo build-for-testing) ${FAST[@]+"${FAST[@]}"} -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
# 着色器要用单独的 Metal 工具链，机器上没有就先装上再编一次。
build || { grep -qiE "metal toolchain|cannot execute tool 'metal'|missing Metal" results/build.log && xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1 && build; } || { grep -E "error:" results/build.log | sort -u | head -80; tail -5 results/metal.log 2>/dev/null; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl ui "$U" appearance dark; xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
APP=$(find build/Build/Products -name LiveTrans.app -maxdepth 2 | head -1); xcrun simctl install "$U" "$APP"
L=(-AppleLanguages "(zh-Hans)" -AppleLocale zh_CN)
shot() { local d t=$SECONDS; xcrun simctl terminate "$U" "$B" 2>/dev/null; d="$(xcrun simctl get_app_container "$U" "$B" data)/tmp/drawn"; rm -f "$d"
  xcrun simctl launch "$U" "$B" -LTScreen "$1" -LTDrawn "${@:2}" "${L[@]}" >/dev/null; for _ in $(seq 1 200); do [ -f "$d" ] && break; sleep 0.2; done; sleep 3
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$1.png" >/dev/null 2>&1; echo "截图 $1 $((SECONDS - t))"; }
all=(-LTSpeechLanguages all)
case "$PART" in
edge) for s in f2f-lines-24 f2f-lines-24-at5 f2f-lines-24-at11 f2f-lines-24-focus f2f-lines-24-focus-at5 f2f-lines-24-timeout f2f-lines-24-dial f2f-lines-24-fan f2f-lines-24-focus-timeout f2f-lines-24-focus-fan solo-lines-24-dial solo-lines-24 solo-lines-24-at5 solo-lines-24-focus solo-lines-24-focus-at5; do shot "$s"; done
  slid() { shot "$1" -LTScroll "$2" "${@:3}"; mv "screenshots/$1.png" "screenshots/$1-slid$2.png"; }
  for n in 40 90; do for s in side-menu account account-usage account-security history archive-year archive-record archive-search projects project-page; do slid $s $n; done; slid custom $n -LTCards 8; done
  slid archive-record 420; slid custom 260 -LTCards 8; slid side-menu 150
  for s in side-menu account account-usage account-devices history archive-year archive-record archive-search projects project-page custom-add; do shot $s; done
  for n in 4 8 12 16 24 32 40; do for s in main-switch main-switch-back; do shot "$s-$n" -LTCards 8; done; done ;;
focus) for n in 3 6 10 16 24 36; do for s in f2f-lines-7-tofocus f2f-lines-7-tonormal solo-lines-7-tofocus solo-lines-7-tonormal; do shot "$s$n"; done; done
  for s in f2f-lines-7-hold f2f-lines-7-focus-hold solo-lines-7-focus f2f-lines-7-focus-fan main-dial account usage-stats plans; do shot "$s"; done ;;
menu) for n in 3 6 10 16 24; do for s in f2f-lines-7-tomenu f2f-lines-7-focus-tomenu solo-lines-7-tomenu solo-lines-7-focus-tomenu f2f-lines-7-focus-tohome solo-lines-7-focus-tohome; do shot "$s$n"; done
    for s in f2f-lines-7-dial-tomenu solo-lines-7-dial-tomenu; do shot "$s$n" "${all[@]}"; done; done
  for s in side-menu side-menu-solo side-menu-face; do shot "$s"; done ;;
caps) for n in 4 10 16 24 34; do for m in split fold melt; do for s in f2f-lines-7-timeout f2f-lines-7-focus-timeout solo-lines-7-timeout; do shot "$s-$m$n"; done; done; done
  shot custom-add -LTCards 3; shot custom -LTCards 8; cp screenshots/custom.png screenshots/custom-8.png; shot main-cards -LTCards 8; shot main-f2f-cards -LTCards 8; shot account-devices; shot account-security; shot account-settings; shot email; shot custom -LTCards 3 ;;
cpu) for s in account-usage usage-stats history archive-day archive-year archive-record archive-search archive-list projects project-page side-menu custom; do shot "$s"; done
  for s in welcome main main-cards main-f2f main-f2f-cards f2f-lines-7 solo-lines-7 f2f-lines-7-focus solo-lines-7-focus side-menu custom history archive-record account-usage; do
    xcrun simctl terminate "$U" "$B" 2>/dev/null; xcrun simctl launch "$U" "$B" -LTScreen "$s" "${L[@]}" >/dev/null; sleep 14
    P=$(pgrep -f "LiveTrans.app/LiveTrans" | head -1); echo "CPU $s"; top -l 5 -s 3 -pid "$P" -stats pid,cpu,mem | grep "^$P" | tail -4; done ;;
tests|cards|lists|hold|tap) ( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & W=$!
  T="testMenuOpensFromEveryState testSoloFocus testMenuKeyClosesMenu testNoticeInFocus testPanelIgnoresVerticalDrags"; [ "$PART" = cards ] && T="testCapsulesSurviveRapidChanges testCardCapsulesOnHome testCustomPage testUnsavedPairCanBeSavedFromHome testStartsFaceToFaceWithCards testCustomPageStopsAtTwelve testNoticeAndCardsShareTheRow testCardsFollowTheMode"; [ "$PART" = hold ] && T="testMenuHoldRenamesAndDeletes testMenuOpensWhileDialIsOpen testMenuOpensFromEveryState testSwipeOpensAndClosesSideMenu testMenuKeyClosesMenu"; [ "$PART" = lists ] && T="testHistorySearchDetailAndUndoDelete testArchiveMonthListsSelectedDay testArchiveMonthDayAndRecord testArchiveYearView testArchiveMonthBackToToday testArchiveSearch testArchiveRecordingPlayback testProjectsBrowseDeleteAndCreate testMoveRecordBetweenProjects testAccountCenterPages testMenuSearchFiltersList testRecordingIsIndependentAndSaved testEmailLoginReturnKeyMovesToPassword"
  [ "$PART" = tap ] && { T=testTapStorm; xcrun simctl spawn "$U" log stream --predicate 'subsystem == "lt.tap"' > results/tap.log 2>&1 & }
  only=(); for t in $T; do only+=("-only-testing:LiveTransUITests/InteractionTests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1; code=$?
  # 模拟器自己没起来（不是测试没过）：再跑一次。
  if [ $code -ne 0 ] && grep -qE "failed to initialize for UI testing|Timed out while enabling automation" results/ui.log; then cp results/ui.log results/ui-first.log
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1; code=$?; fi
  touch results/stop; wait $W; grep -E "Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-300; exit $code ;;
esac
