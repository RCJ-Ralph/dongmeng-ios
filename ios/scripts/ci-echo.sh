#!/usr/bin/env bash
# 回声消除：核心包，EchoCheckUITests（真开话筒、真放声音），再跑面对面锁住说话的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; core=0
swift test --package-path Packages/LiveTransCore > results/core.log 2>&1; core=$?
grep -E "error:|Test Case.*failed|Executed" results/core.log | sort -u | cut -c1-300 | head -40
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
grep -E "warning:.*(AudioIO|Echo|SpeechLine)" results/build.log | sort -u | head -20
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许"
system_profiler SPAudioDataType 2>/dev/null | head -40 > results/audio-devices.txt
O=("-only-testing:LiveTransUITests/EchoCheckUITests")
for t in FaceToFaceLockTalk FaceToFaceLockedTalkEndsWhenQuiet; do O+=("-only-testing:LiveTransUITests/InteractionTests/test$t"); done
# 老测试的 save() 靠脚本在沙箱外截图
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
for i in 1 2 3; do
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/echo.mp4" > /dev/null 2>&1 & r=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  kill -INT $r; wait $r
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^ECHO|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-700
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
touch results/stop; wait $SHOTS; rm -f results/stop
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
