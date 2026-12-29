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
xcrun simctl spawn "$U" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl spawn "$U" defaults write com.apple.Preferences DidShowContinuousPathIntroduction -bool true
case "$PART" in
r1) for i in 1 2 3; do shot "rec-try-$i" f2f-lines-0-rec; xcrun simctl spawn "$U" launchctl list | grep "$B" || echo "第 $i 次：App 不在运行"; done; shot f2f-lines-0-rec f2f-lines-0-rec
  find ~/Library/Logs/DiagnosticReports "$HOME/Library/Developer/CoreSimulator/Devices/$U" -name '*.ips' 2>/dev/null | grep -i livetrans | head -5 | while read -r f; do cp "$f" results/; echo "崩溃记录 $f"; done
  each project-new usage-stats usage-stats-day usage-lang usage-lang-day account-usage plans; slid account-usage 90 ;;
r2) each account account-settings account-security account-devices; slid account 90
  for n in 1 3 8 12; do shot "custom-$n" custom -LTCards $n; done; shot custom-add-3 custom-add -LTCards 3; shot custom-swipe-64-3 custom-swipe-64 -LTCards 3; slid custom 90 -LTCards 8 ;;
esac
ls screenshots | wc -l
