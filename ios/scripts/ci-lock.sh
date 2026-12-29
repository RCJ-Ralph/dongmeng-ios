#!/bin/bash
set -uo pipefail
mkdir -p results screenshots
if [ "$PART" = old ]; then
  sed -i '' 's/, !Task.isCancelled else { return }$/ else { return }/' App/Views/FaceToFace/TalkLock.swift
  grep -n "Task.sleep" App/Views/FaceToFace/TalkLock.swift
fi
U=$(cat .sim-udid)
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
for i in 1 2 3; do
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/testFaceToFaceLockGoesBackWhenReleasedAsItAppears -test-iterations 4 CODE_SIGNING_ALLOWED=NO >> results/ui.log 2>&1
  grep -q "^Test Case.*started" results/ui.log && break; echo "第 $i 次没能开始"; done
grep -E "Test Case.*(passed|failed)|error: -" results/ui.log | cut -c1-260
exit 0
