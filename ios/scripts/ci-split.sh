#!/usr/bin/env bash
# 中线可拉：核心包里的算法、MidlineUITests，再截两头和拉低开转盘的图。平常大小、SE、Pro Max 各一遍。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots/ends results; bad=0; core=0
[ "$PART" = normal ] && { swift test --package-path Packages/LiveTransCore --filter "MidlineTests|LongSentenceTests|PositionBarTests" 2>&1 | grep -E "error:|Test Case.*(passed|failed)|Executed" | cut -c1-300; core=${PIPESTATUS[0]}; }
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
make() { T=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])"); U=$(xcrun simctl create part "$1" "$T") || exit 1; xcrun simctl boot "$U"; }
[ "$PART" = se ] && make "iPhone SE (3rd generation)"
[ "$PART" = max ] && make "iPhone 16 Pro Max"
xcrun simctl bootstatus "$U" -b >/dev/null
A=$(find build/Build/Products -name "LiveTrans.app" | head -1); I=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$A/Info.plist"); xcrun simctl install "$U" "$A"
shot() { n=$1; shift; xcrun simctl terminate "$U" "$I" 2>/dev/null; xcrun simctl launch "$U" "$I" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN -LTPanelIdle 600 "$@" > /dev/null; sleep 9; xcrun simctl io "$U" screenshot "screenshots/ends/$PART-$n.png" > /dev/null 2>&1; }
shot warm -LTScreen f2f-lines-7-three
shot top -LTScreen f2f-lines-7-three -LTMidline -400
shot low -LTScreen f2f-lines-7-three -LTMidline 400
shot focus-top -LTScreen f2f-lines-7-three-focus -LTMidline -400
shot focus-low -LTScreen f2f-lines-7-three-focus -LTMidline 400
shot low-dial -LTScreen f2f-lines-7-three-dial -LTMidline 400
shot long-low -LTScreen f2f-lines-7-long -LTMidline 400
shot long-top -LTScreen f2f-lines-7-long -LTMidline -400
shot idle-low -LTScreen main-f2f -LTMidline 400
shot idle-top -LTScreen main-f2f -LTMidline -400
xcrun simctl terminate "$U" "$I" 2>/dev/null
for i in 1 2 3; do
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/split-$PART.mp4" > /dev/null 2>&1 & r=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" -only-testing:LiveTransUITests/MidlineUITests CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  kill -INT $r; wait $r
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^MIDLINE|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-500
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
