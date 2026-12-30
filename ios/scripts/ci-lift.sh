#!/usr/bin/env bash
# 长句停住那条，换了量法：同一份代码连跑 6 遍，每遍都打印 App 记下的手指和字幕。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl launch "$U" com.apple.Preferences > /dev/null 2>&1; sleep 60
for i in 1 2 3 4 5 6; do uptime | sed "s/.*averages*:/负载/"
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testLongSentenceStaysWhereTheFingerStopped -only-testing:LiveTransUITests/InteractionTests/testLongSentenceRestsAtItsEnd CODE_SIGNING_ALLOWED=NO > results/t$i.log 2>&1 || bad=1
  echo "== 第 $i 遍"; grep -hE "^ROLL|Test Case.*(passed|failed)|error: -|Executed" results/t$i.log | cut -c1-300 | sort -u
done
exit $bad
