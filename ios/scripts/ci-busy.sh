#!/usr/bin/env bash
# 同一条测试单独连跑几遍，过几次算几次，不「跑到过为止」。lock：锁定说话 8 遍；method：小键、两只话筒、录音时间各 4 遍。
# 不录像；每张截图用了几秒也写下来。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl privacy "$U" grant microphone com.livetrans.ios || true
O=(); only() { O+=("-only-testing:LiveTransUITests/InteractionTests/test$1"); }
case "$PART" in
  lock) N=8; only FaceToFaceLockTalk ;;
  ask) N=3; only NewTranslationInProjectAsksWhileRecording ;;
  dial) N=2; O+=("-only-testing:LiveTransUITests/KeyTapUITests/testHoldingFromTheDialPicksNothing") ;;
  method) N=4; only BrandKeyFansOut; only FaceToFaceMicrophonesAreAlwaysThere; only RecordingTimeMovesIntoKeys ;;
esac
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req); a=$SECONDS
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done" && echo "SHOT $n $((SECONDS - a))s" >> results/shots.txt; done; sleep 0.2; done ) & SHOTS=$!
# ask：查询慢的时候 App 和整台机器在忙什么。每 15 秒抓一次。
SP=; ( while [ ! -f results/stop ]; do echo "$(date -u +%T) $(top -l 2 -s 1 -o cpu -n 6 -stats command,cpu | tail -6 | tr -s ' ' | paste -sd'|' -)" >> results/top.txt; sleep 5; done ) & SP=$!
for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" -test-iterations $N "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-700
echo "过 $(grep -cE '^Test Case.* passed' results/test.log) 次，没过 $(grep -cE '^Test Case.* failed' results/test.log) 次"; cat results/shots.txt 2>/dev/null
touch results/stop; wait $SHOTS; [ -n "$SP" ] && wait $SP; rm -f results/stop
cp "$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/Documents/busy.txt" results/busy.raw && xcrun swift-demangle -simplified < results/busy.raw > results/busy.txt; D="$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/Documents"; cat "$D/env.txt"; wc -lc "$D/err.txt"; head -c 60000 "$D/err.txt" > results/err.txt; head -c 3000 "$D/err.txt" | cut -c1-300; rm -f results/busy.raw; grep -c 闲 results/busy.txt
rm -rf results/*.xcresult
exit $bad
