#!/usr/bin/env bash
# 录屏看 7 条改动：平时的样子一遍，开了「减弱动态效果」再一遍。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
one() {
  for i in 1 2 3; do
    xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$2-$1.mp4" > /dev/null 2>&1 & r=$!
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$1 CODE_SIGNING_ALLOWED=NO > results/$2-$1.log 2>&1
    kill -INT $r; wait $r
    grep -q "^Test Case.*started" results/$2-$1.log && break; echo "$1 第 $i 次没能开始"; done
  echo "== $2 $1"; grep -E "Test Case.*(passed|failed)|error: -" results/$2-$1.log | cut -c1-260
}
if [ "$1" = plain ]; then
  for t in testSevenSwipe testSevenAdd testSevenSignOut testSevenFocus testSoloMicrophoneAndRecording testSoloNewSentenceWhileScrubbing; do one $t plain; done; exit 0
fi
xcrun simctl spawn "$U" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
for t in testSevenSwipe testSevenAdd testSevenFocus testSevenFull testSevenStats; do one $t calm; done
exit 0
