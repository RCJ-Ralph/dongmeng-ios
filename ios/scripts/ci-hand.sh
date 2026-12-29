#!/usr/bin/env bash
# 整套手感：核心包全部测试，HandUITests 逐条数次数，再跑改动会碰到的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; core=0
swift test --package-path Packages/LiveTransCore > results/core.log 2>&1; core=$?
grep -E "error:|Test Case.*failed|Executed" results/core.log | sort -u | cut -c1-300 | head -40
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
grep -E "warning:.*(Hand|Midline|KeyStage)" results/build.log | sort -u | head -20
xcrun simctl bootstatus "$U" -b >/dev/null
O=("-only-testing:LiveTransUITests/HandUITests")
for t in FaceToFaceLockTalk FaceToFaceLockedTalkEndsWhenQuiet HoldAndPushEntersFocus LanguagesStayPutWhileTranslating; do O+=("-only-testing:LiveTransUITests/InteractionTests/test$t"); done
for i in 1 2 3; do
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/hand.mp4" > /dev/null 2>&1 & r=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  kill -INT $r; wait $r
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^HAND|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-700
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
