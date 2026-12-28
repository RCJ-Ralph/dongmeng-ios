#!/usr/bin/env bash
# 松手时蓝边留不留在话筒上：old 去掉撑大小那一行，new 是修好的。new 顺便拍面对面那一行胶囊，看圆弧淡出。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
if [ "$PART" = old ]; then
  sed -i '' '/^            Color.clear$/d' App/Views/FaceToFace/TalkLight.swift
  ! grep -q 'Color.clear' App/Views/FaceToFace/TalkLight.swift || { echo 没改到; exit 1; }
fi
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/ring$i.xcresult" -only-testing:LiveTransUITests/RingTests CODE_SIGNING_ALLOWED=NO > results/ring.log 2>&1; s=$?
  grep -q "^Test Case.*started" results/ring.log && break; echo "第 $i 次没能开始"; done
grep -hE "^RING|Test Case.*(passed|failed)|error: -" results/ring.log | cut -c1-300
xcrun xcresulttool export attachments --path "results/ring$i.xcresult" --output-path screenshots/ring > /dev/null 2>&1
rm -rf results/*.xcresult
if [ "$PART" = new ]; then
  A=com.livetrans.ios
  xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
  for n in 1 2 3 4; do
    xcrun simctl launch --terminate-running-process "$U" $A -LTScreen main-f2f-cards -LTCards 8 -AppleLanguages "($([ $n -gt 2 ] && echo en || echo zh-Hans))" > /dev/null; sleep $((8 + n * 3))
    xcrun simctl io "$U" screenshot "screenshots/arc-$n.png" > /dev/null 2>&1
  done
fi
exit $s
