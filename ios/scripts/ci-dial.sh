#!/usr/bin/env bash
# 转盘：old 把修法关掉，new 是修好的。每条录像，App 记下每一帧转到哪。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
if [ "$PART" = old ]; then
  sed -i '' 's/guard touch.allowsTap else { return }/_ = touch.allowsTap/' App/Views/Dial/LanguageDial.swift
  [ "$(grep -c '_ = touch.allowsTap' App/Views/Dial/LanguageDial.swift)" = 2 ] || { echo 没改到; exit 1; }
fi
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
bad=0
for t in testLetterRingStopsUnderThePointerInChinese testLetterRingStopsUnderThePointerInEnglish testNameRingStopsUnderThePointer testSidesStayPutWhileTheDialTurns; do
  from=$(date '+%Y-%m-%d %H:%M:%S')
  for i in 1 2 3; do
    xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$t.mp4" > /dev/null 2>&1 & r=$!
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/DialTests/$t CODE_SIGNING_ALLOWED=NO > results/$t.log 2>&1
    kill -INT $r; wait $r
    grep -q "^Test Case.*started" results/$t.log && break; echo "$t 第 $i 次没能开始"; done
  echo "== $t"; grep -hE "^LAND|^STEP|Test Case.*(passed|failed)|error: -" results/$t.log | cut -c1-300
  xcrun simctl spawn "$U" log show --start "$from" --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "DIAL "' 2>/dev/null | grep DIAL | sed 's/^[0-9-]* \([0-9:.]*\).*DIAL/\1/' > results/$t-frames.txt
  wc -l results/$t-frames.txt
  grep -q "^Test Case.*passed" results/$t.log || bad=1
done
exit $bad
