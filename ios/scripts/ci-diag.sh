#!/usr/bin/env bash
# 诊断：系统最大一档字体逐屏截图；再开「减弱动态效果」跑几条界面测试。只在诊断分支上。
set -uo pipefail
if [ -n "${LT_DIAG_CORE:-}" ]; then (cd Packages/LiveTransCore && swift test 2>&1 | grep -E "error:|failed|Executed|recorded an issue|Test run with" | head -40); fi
BASE=$(cat .sim-udid); B=com.livetrans.ios; mkdir -p results screenshots
xcrun simctl boot "$BASE" 2>/dev/null || true
xcrun simctl bootstatus "$BASE" -b >/dev/null
xcrun simctl ui "$BASE" appearance dark
xcrun simctl status_bar "$BASE" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$BASE" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
xcrun simctl ui "$BASE" content_size accessibility-extra-extra-extra-large
for screen in welcome email main main-dial main-f2f main-notice-mic main-notice-unavailable main-notice-f2f side-menu side-menu-face-rec side-menu-search-none account account-usage usage-stats usage-stats-day usage-lang account-security account-devices account-settings plans history archive-day archive-record archive-search archive-year archive-move projects project-page project-new solo-lines-7 solo-lines-7-rec-hour solo-lines-7-focus-rec f2f-lines-7 f2f-lines-7-fan f2f-lines-7-focus-rec-hour f2f-lines-7-near-lock; do
  xcrun simctl terminate "$BASE" $B 2>/dev/null || true
  xcrun simctl launch "$BASE" $B -LTScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN >/dev/null
  for i in 1 2 3 4; do
    sleep 8
    xcrun simctl io "$BASE" screenshot --type=png --mask=ignored "screenshots/big-$screen.png" >/dev/null 2>&1
    [ "$(stat -f%z "screenshots/big-$screen.png" 2>/dev/null || echo 0)" -gt 70000 ] && break
  done
done
ls screenshots | wc -l
xcrun simctl ui "$BASE" content_size large
xcrun simctl spawn "$BASE" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
xcrun simctl terminate "$BASE" $B 2>/dev/null || true
xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$BASE" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO | tail -2
only=(); for t in $LT_DIAG_TESTS; do only+=("-only-testing:LiveTransUITests/InteractionTests/$t"); done
( while [ ! -f results/stop ]; do
    for req in screenshots/.requests-0/*.req; do
      [ -e "$req" ] || continue
      name=$(basename "$req" .req)
      xcrun simctl io "$BASE" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && rm -f "$req" && touch "screenshots/.requests-0/$name.done"
    done
    sleep 0.2
  done ) &
w=$!
xcodebuild test-without-building -retry-tests-on-failure -test-iterations 2 -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$BASE" \
  -derivedDataPath build "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/diag.log 2>&1
code=$?
touch results/stop; wait $w
grep -E "Test Case.*(passed|failed)|error:|\*\* TEST" results/diag.log | cut -c1-220
exit $code
