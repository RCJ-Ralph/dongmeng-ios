#!/usr/bin/env bash
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
mkdir -p screenshots/.requests-0
# 测试要截图时丢一个请求文件，这里在沙箱外拍。没有它，测试会在截图那步等满 120 秒算没过。
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
one() { # 测试 名字
  local n=$2 i
  xcrun simctl spawn "$U" log stream --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "ASK "' > results/ask-$n.log 2>&1 & local l=$!
  for i in 1 2 3; do
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$1 CODE_SIGNING_ALLOWED=NO > results/ui-$n.log 2>&1
    grep -q "^Test Case.*started" results/ui-$n.log && break; echo "$n 第 $i 次没能开始"; done
  sleep 1; kill $l 2>/dev/null
  echo "== $n $(uptime | sed 's/.*load/load/')"
  grep -E "Test Case.*(passed|failed)|error: -" results/ui-$n.log | cut -c1-260
  grep -oE "抬手 速度 .*" results/ask-$n.log | grep -v "速度 -\?0.00" | sed 's/^/   /'
}
if [ "$PART" = hold ]; then
  for i in 1 2 3 4 5; do for old in YES NO; do for t in testLongSentenceStaysWhereTheFingerStopped testLongSentenceRestsAtItsEnd; do
    export TEST_RUNNER_LTOLD=$old; [ $old = YES ] && w=旧 || w=新; one $t "$w-$t-$i"; done; done; done
  one testFaceToFaceNewSentenceWhileLookingBack 新-面对面往回看; one testSoloNewSentenceWhileLookingBack 新-单向往回看
else
  for i in 1 2 3; do for warm in no yes; do
    xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
    if [ $warm = yes ]; then
      xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
      xcrun simctl launch "$U" com.livetrans.ios -LTScreen project-new >/dev/null || true
      for ((k = 0; k < 60; k++)); do pgrep -x kbd >/dev/null && break; sleep 2; done
      echo "键盘进程等了 $((k * 2)) 秒"; sleep 20; xcrun simctl terminate "$U" com.livetrans.ios 2>/dev/null || true
    fi
    one testProjectEditorSwapsLanguagesAndFocusesName "先弹键盘-$warm-$i"; done; done
fi
touch results/stop; wait $SHOTS
exit 0
