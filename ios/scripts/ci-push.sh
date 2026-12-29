#!/usr/bin/env bash
# 菜单键推着走：MenuPushTests 在平常大小和 iPhone SE 上各跑一遍，录像，截图导出来看。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; core=0; SUITE=MenuPushTests
[ "$PART" = voice ] && { SUITE=SoloVoiceUITests; swift test --package-path Packages/LiveTransCore --filter "SoloVoiceTests|TTSPlaybackRouteTests" 2>&1 | grep -E "error:|Test Case.*(passed|failed)|Executed"; core=${PIPESTATUS[0]}; }
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
[ "$PART" = se ] && { T=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])"); U=$(xcrun simctl create small "iPhone SE (3rd generation)" "$T") || exit 1; xcrun simctl boot "$U"; }
xcrun simctl bootstatus "$U" -b >/dev/null
for i in 1 2 3; do
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/push-$PART.mp4" > /dev/null 2>&1 & r=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" -only-testing:LiveTransUITests/$SUITE CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  kill -INT $r; wait $r
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^(PUSH|VOICE)|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-500
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
