#!/usr/bin/env bash
# 全部页面的静止画面，原分辨率 PNG；按 PART 分给几台机器同时拍。
set -uo pipefail
U=$(cat .sim-udid); B=$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER: .*' project.yml | head -1 | cut -d' ' -f2); mkdir -p screenshots results
build() { xcodebuild $([ "$PART" = g5 ] && echo build-for-testing || echo build) -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
build || { grep -qiE "metal toolchain|cannot execute tool 'metal'|missing Metal" results/build.log && xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1 && build; } || { grep -E "error:" results/build.log | sort -u | head -80; tail -5 results/metal.log 2>/dev/null; exit 1; }
echo "编译好 $SECONDS"
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl ui "$U" appearance dark; xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$U" "$(find build/Build/Products -name LiveTrans.app -maxdepth 2 | head -1)"
# shot <文件名> <画面> [参数…]
shot() { local d t=$SECONDS; xcrun simctl terminate "$U" "$B" 2>/dev/null; d="$(xcrun simctl get_app_container "$U" "$B" data)/tmp/drawn"; rm -f "$d"
  xcrun simctl launch "$U" "$B" -LTScreen "$2" -LTDrawn -LTRich YES "${@:3}" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN >/dev/null; for _ in $(seq 1 200); do [ -f "$d" ] && break; sleep 0.2; done; [ -f "$d" ] || echo "没画出来 $1"; sleep 3
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$1.png" >/dev/null 2>&1; echo "截图 $1 $((SECONDS - t))"; }
each() { for s in "$@"; do shot "$s" "$s"; done; }
slid() { shot "$1-slid$2" "$1" -LTScroll "$2" "${@:3}"; }
all=(-LTSpeechLanguages all)
case "$PART" in
g1) each welcome email main main-f2f
  for s in main-dial main-f2f-dial; do shot "$s" "$s" "${all[@]}"; done; each main-key-recording main-f2f-key-recording
  for n in 2 8; do shot "main-cards-$n" main-cards -LTCards $n; done; shot main-f2f-cards-8 main-f2f-cards -LTCards 8
  each main-notice-{connecting,mic,error,offline,cut,device,busy,unavailable,ended,denied,login,usage80,usage90,usage100,cloudfull,saved}
  for n in 1 3 8 12; do shot "custom-$n" custom -LTCards $n; done; shot custom-add-3 custom-add -LTCards 3; shot custom-swipe-64-3 custom-swipe-64 -LTCards 3; slid custom 90 -LTCards 8 ;;
g2) each solo-lines-0-say solo-lines-1 solo-lines-3 solo-lines-7 solo-lines-24-wait solo-lines-24-rec solo-lines-24-rec-hour solo-lines-24-long solo-lines-24 solo-lines-24-at5 solo-lines-24-device
  shot solo-lines-24-dial solo-lines-24-dial "${all[@]}"
  each solo-lines-0-focus solo-lines-7-focus solo-lines-24-focus-say solo-lines-24-focus-rec solo-lines-24-focus-rec-hour solo-lines-24-long-focus solo-lines-24-focus solo-lines-24-focus-at5 solo-lines-24-focus-device solo-lines-24-focus-usage90
  each side-menu side-menu-solo side-menu-solo-rec side-menu-face side-menu-face-rec side-menu-face-focus side-menu-face-timeout side-menu-search side-menu-search-none; slid side-menu 90 ;;
g3) each f2f-lines-0 f2f-lines-0-rec f2f-lines-0-linking f2f-lines-1 f2f-lines-3 f2f-lines-7 f2f-lines-24-near f2f-lines-24-far f2f-lines-24-near-offer f2f-lines-24-near-lock f2f-lines-24-far-lock f2f-lines-24-rec f2f-lines-24-rec-hour f2f-lines-24-long f2f-lines-24 f2f-lines-24-at5 f2f-lines-24-fan f2f-lines-24-timeout f2f-lines-24-offline f2f-lines-24-usage90-circle
  shot f2f-lines-24-dial f2f-lines-24-dial "${all[@]}"
  each f2f-lines-0-focus f2f-lines-7-focus f2f-lines-24-focus-near f2f-lines-24-focus-far f2f-lines-24-focus-near-lock f2f-lines-24-focus-rec f2f-lines-24-focus-rec-hour f2f-lines-24-focus-fan f2f-lines-24-focus-timeout f2f-lines-24-long-focus f2f-lines-24-focus f2f-lines-24-focus-at5 ;;
g4) each account account-usage usage-stats usage-stats-day usage-lang usage-lang-day account-security account-devices account-settings plans history archive-day archive-list archive-record archive-search archive-year archive-move projects project-page project-new
  for s in account account-usage history archive-year archive-record archive-list project-page; do slid $s 90; done ;;
g5) ( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & W=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testGalleryPopups CODE_SIGNING_ALLOWED=NO > results/ui.log 2>&1
  touch results/stop; wait $W; grep -E "Test Case.*(passed|failed)|error:" results/ui.log | cut -c1-300 ;;
esac
ls screenshots | wc -l
