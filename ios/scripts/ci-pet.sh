#!/usr/bin/env bash
# 跳鼠进登录页的小测试。login：登录这一路原来的全部；pet：跳鼠自己的全部；look：小屏、大屏上键盘弹着时框和键完整，再截几种样子。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Jerboa|LoginField|EmailLogin|LaunchFlow|LaunchStage" | sed "s#$PWD/##" | sort -u | head -20
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
if [ "$PART" = look ]; then
  APP=build/Build/Products/Debug-iphonesimulator/LiveTrans.app; xcrun simctl install "$U" "$APP"
  xcrun simctl status_bar "$U" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  for s in welcome email email-name email-cover email-peek email-wrong email-busy email-wait email-sleep email-tail-at-100 email-tail-at-300 email-tail-at-450 email-tail-at-600 email-tail-at-900 email-at-180 email-at-480; do
    xcrun simctl terminate "$U" com.livetrans.ios 2>/dev/null
    d="$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/tmp/drawn"; rm -f "$d"
    xcrun simctl launch "$U" com.livetrans.ios -LTScreen "$s" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN -LTDrawn >/dev/null
    for _ in $(seq 1 200); do [ -f "$d" ] && break; sleep 0.2; done; sleep 3
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$s.png" >/dev/null 2>&1 && echo "截图 $s"
  done
fi
source scripts/ci-watch.sh; settle
run() { # 名字 手机 哪几条
  local name=$1 u=$2 o=() t; shift 2; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$u" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1 || bad=1
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
}
: > results/test.log; watch_hang results/test.log
want=0
case "$PART" in
login) want=14; run login "$U" EmailArrivalUITests;;
pet) want=10; run pet "$U" JerboaUITests;;
look) want=4
  RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])")
  xcrun simctl shutdown "$U"
  for k in "se:iPhone SE (3rd generation)" "max:iPhone 16 Pro Max"; do
    v=$(xcrun simctl create "pet-${k%%:*}" "${k#*:}" "$RT") || { bad=1; echo "没有 $k"; continue; }
    xcrun simctl boot "$v"; xcrun simctl bootstatus "$v" -b >/dev/null
    echo "== $k" | tee -a results/test.log
    run "${k%%:*}" "$v" JerboaUITests/testFormStaysWholeAboveTheKeyboard JerboaUITests/testFormStaysWholeWithLargeText
    xcrun simctl shutdown "$v"
  done;;
esac
watch_end
grep -hE "^== |^PET|^FELT|^ARRIVE|^KEYS|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-900
n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; [ "$n" = "$want" ] || bad=1
rm -rf results/*.xcresult
exit $bad
