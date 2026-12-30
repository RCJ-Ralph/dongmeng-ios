#!/usr/bin/env bash
# 改前（smooth-old 里那几个文件）和改后各编一份，在同一台机器上交替量三轮。只量，不判过没过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots
F="App/Views/FaceToFace/SplitRoll.swift App/Views/Solo/SoloSubtitles.swift App/Views/FaceToFace/DuoMics.swift"
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$1" CODE_SIGNING_ALLOWED=NO SWIFT_OPTIMIZATION_LEVEL=-O > "results/build-$1.log" 2>&1; }
b new || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b new; } || { grep "error:" results/build-new.log | sort -u | head -40; exit 1; }
for f in $F; do cp "$f" "results/$(basename $f).new"; cp "scripts/smooth-old/$(basename $f)" "$f"; done
b old || { grep "error:" results/build-old.log | sort -u | head -40; exit 1; }
for f in $F; do cp "results/$(basename $f).new" "$f"; done
xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
bad=0
for i in 1 2 3; do for v in old new; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$v" -only-testing:LiveTransUITests/LoadProbe CODE_SIGNING_ALLOWED=NO > "results/$v$i.log" 2>&1 || bad=1
  echo "== $v 第 $i 轮"; grep -E "measured \[|Test Case.*(failed)|error: -" "results/$v$i.log" | sed -E 's/, performanceMetricID.*//' | cut -c1-420
done; done
exit $bad
