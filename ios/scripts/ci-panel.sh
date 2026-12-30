#!/usr/bin/env bash
# 面板有没有过渡：debug 是平时测试用的编法，release 用正式包的优化（留着测试入口）。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
O=(); [ "$PART" = release ] && O=(SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=s)
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO ${O[@]+"${O[@]}"} > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcodebuild -version | tr '\n' ' '; xcrun simctl list devices | grep "$U"
xcrun simctl bootstatus "$U" -b >/dev/null
bad=0
for t in testPanelMovesSolo testPanelMovesSoloAfterOpening testPanelMovesFaceAfterOpening testChooseAfterCapsuleWithFour testChooseAfterCapsuleWithAll testChooseAfterCapsuleFaceWithFour; do
  from=$(date '+%Y-%m-%d %H:%M:%S')
  for i in 1 2 3; do
    xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$t.mp4" > /dev/null 2>&1 & r=$!
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/PanelTests/$t CODE_SIGNING_ALLOWED=NO > results/$t.log 2>&1
    kill -INT $r; wait $r
    grep -q "^Test Case.*started" results/$t.log && break; echo "$t 第 $i 次没能开始"; done
  echo "== $t"; grep -hE "^PICK|Test Case.*(passed|failed)|error: -" results/$t.log | cut -c1-300
  xcrun simctl spawn "$U" log show --start "$from" --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "PANEL "' 2>/dev/null | grep -oE 'PANEL [0-9.]+ -?[0-9.]+' > results/$t-frames.txt
  grep -h '^STEP' results/$t.log > results/$t-steps.txt
  python3 - results/$t-steps.txt results/$t-frames.txt <<'P'
import sys
s=[l.rsplit(' ',1) for l in open(sys.argv[1],encoding='utf-8')]; s=[(n[5:],float(t)) for n,t in s]
f=[tuple(map(float,l.split()[1:])) for l in open(sys.argv[2])]
for i,(n,t) in enumerate(s):
    e=s[i+1][1] if i+1<len(s) else t+4
    g=[(a,p) for a,p in f if t<=a<e]; m=[a for a,p in g if .02<p<.98]
    print('FRAMES',n,'中间帧',len(m),'用时 %.2f 秒'%(m[-1]-m[0]) if m else '没有中间帧',' '.join('%.2f'%p for a,p in g[:24]))
P
  grep -q "^Test Case.*passed" results/$t.log || bad=1
done
exit $bad
