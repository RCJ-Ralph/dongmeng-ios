#!/usr/bin/env bash
# 自定义页、主页胶囊：冻结的几屏、CPU，和相关的界面测试（录像）。
set -uo pipefail
U=$(cat .sim-udid); B=$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER: .*' project.yml | head -1 | cut -d' ' -f2); mkdir -p screenshots results
xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1 || { grep -E "error:" results/build.log | sort -u | head -60; exit 1; }
grep -E "warning:.*(App/Views/(Capsules|Custom)|CapsuleFlow|Preferences)" results/build.log | sort -u | head -30
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl ui "$U" appearance dark
xcrun simctl status_bar "$U" override --time 9:41
APP=$(find build/Build/Products -name LiveTrans.app -maxdepth 2 | head -1); xcrun simctl install "$U" "$APP"
L=(-AppleLanguages "(zh-Hans)" -AppleLocale zh_CN)
if [ "${PART:-}" = frames ]; then
for v in "main-cards 1" "main-cards 2" "main-cards 4" "main-cards 8" "main-cards 12" "main-f2f-cards 8" "custom 1" "custom 3" "custom 8" "custom 12" "custom-add 3" "custom-swipe-28 3" "custom-swipe-44 3" "custom-swipe-64 3" "custom-add 8" "f2f-lines-7-rec 1" "side-menu 1" "account 3" "welcome-at-400 1" "welcome-at-1700 1" "welcome-at-3200 1"; do
  set -- $v
  xcrun simctl terminate "$U" "$B" 2>/dev/null
  xcrun simctl launch "$U" "$B" -LTScreen "$1" -LTCards "$2" "${L[@]}" >/dev/null; sleep 14
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$1-$2.png" >/dev/null 2>&1; echo "截图 $v"
done
P1() { P=$(pgrep -f "LiveTrans.app/LiveTrans" | head -1); echo "CPU $1"; top -l 5 -s 3 -pid "$P" -stats pid,cpu,mem | grep "^$P"; }
xcrun simctl terminate "$U" "$B" 2>/dev/null; xcrun simctl launch "$U" "$B" -skipLogin -LTCards 12 -LTSpeechLanguages all "${L[@]}" >/dev/null; sleep 20; P1 "胶囊自己流"; sleep 60; P1 "胶囊停下"
for s in f2f-lines-7-rec welcome custom side-menu solo-lines-7; do xcrun simctl terminate "$U" "$B" 2>/dev/null; xcrun simctl launch "$U" "$B" -LTScreen "$s" -LTCards 6 "${L[@]}" >/dev/null; sleep 25; P1 "$s"; done; sleep 25; xcrun simctl terminate "$U" "$B"; xcrun simctl launch "$U" "$B" -LTScreen welcome "${L[@]}" >/dev/null; sleep 60; P1 "welcome 一分钟后"
exit 0
fi
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & W=$!
only=(); for t in testCardCapsulesOnHome testUnsavedPairCanBeSavedFromHome testStartsFaceToFaceWithCards testCustomPage testPanelFollowsFinger testRecordingTimeMovesIntoKeys; do only+=("-only-testing:LiveTransUITests/InteractionTests/$t"); done
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "${only[@]}" CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1; code=$?
touch results/stop; wait $W; grep -E "Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-300
exit $code
