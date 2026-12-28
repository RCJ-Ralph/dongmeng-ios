#!/usr/bin/env bash
# 开场、登录页、菜单标题：冻结的几帧 + 录两段真的打开。
set -uo pipefail
U=$(cat .sim-udid); B=$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER: .*' project.yml | head -1 | cut -d' ' -f2); mkdir -p screenshots results
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl ui "$U" appearance dark
xcrun simctl status_bar "$U" override --time 9:41
xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1 || { grep -E "error:" results/build.log | sort -u | head -40; exit 1; }
APP=$(find build/Build/Products -name LiveTrans.app -maxdepth 2 | head -1); xcrun simctl install "$U" "$APP"
L=(-AppleLanguages "(zh-Hans)" -AppleLocale zh_CN)
if [ "${PART:-}" = frames ]; then
for s in main side-menu welcome-at-0 welcome-at-200 welcome-at-400 welcome-at-700 welcome-at-1000 welcome-at-1300 welcome-at-1700 welcome-at-2200 welcome-at-3200 welcome-at-6000 welcome-at-9000 welcome-at-14000 opening-at-0 opening-at-600 opening-at-1200 opening-at-1600 opening-at-1900 opening-at-2100 opening-at-2300 opening-at-2600 opening-at-3200 login-at-300 login-at-1200 login-at-1700 login-at-2100 login-at-2500 login-at-2700 login-at-2900 login-at-3200 login-at-4000; do
  xcrun simctl terminate "$U" "$B" 2>/dev/null
  xcrun simctl launch "$U" "$B" -LTScreen "$s" "${L[@]}" >/dev/null; sleep 12
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$s.png" >/dev/null 2>&1; echo "截图 $s"
done
for v in "opening -skipLogin -LTOpening" "welcome -LTScreen welcome"; do
  set -- $v; n=$1; shift
  xcrun simctl terminate "$U" "$B" 2>/dev/null; sleep 1
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/video-$n.mp4" & R=$!
  sleep 2; xcrun simctl launch "$U" "$B" "$@" "${L[@]}" >/dev/null; sleep 24
  kill -INT $R; wait $R
done
for s in main welcome main-dial main-f2f side-menu f2f-lines-7 f2f-lines-7-near f2f-lines-24 f2f-lines-7-focus-near solo-lines-7 f2f-lines-7-rec; do xcrun simctl terminate "$U" "$B" 2>/dev/null; xcrun simctl launch "$U" "$B" -LTScreen "$s" "${L[@]}" >/dev/null; sleep 22
  P=$(pgrep -f "LiveTrans.app/LiveTrans" | head -1); echo "CPU $s"; top -l 4 -s 3 -pid "$P" -stats pid,cpu,mem | grep "^$P" ; done
exit 0
fi
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & W=$!
only=(); for t in testOpeningLandsOnHome testLoginPageAndEmail testSigningOutShowsLoginPage testDraggingLetterRingOpensDial testFaceToFaceMicrophonesAreAlwaysThere testTapLetterSelectsThatLetter; do only+=("-only-testing:LiveTransUITests/InteractionTests/$t"); done
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1; code=$?
touch results/stop; wait $W; grep -E "Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-260
exit $code
