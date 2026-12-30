#!/usr/bin/env bash
# 转盘接缝淡出淡入。seam：新加的那条，平常一遍、减弱动态效果一遍，都录像。dial：别的转盘测试照旧全过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots/.requests-0 results; bad=0
if [ "$PART" = old ]; then cp scripts/old/LanguageDial.swift.txt App/Views/Dial/LanguageDial.swift; cp scripts/old/DialBelts.swift.txt App/Views/Dial/DialBelts.swift; cp scripts/old/PanelFace.swift.txt App/Views/FaceToFace/PanelFace.swift; cp scripts/old/DialLanguage.swift.txt App/Languages/DialLanguage.swift; fi
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
run() { # 名字 是否录像 测试…
  local n=$1 v=$2 r= i t a=(); shift 2; for t; do a+=("-only-testing:LiveTransUITests/$t"); done
  for i in 1 2 3; do
    [ $v = 1 ] && { xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$n.mp4" > /dev/null 2>&1 & r=$!; }
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "${a[@]}" CODE_SIGNING_ALLOWED=NO > results/$n.log 2>&1
    local s=$?; [ -n "$r" ] && { kill -INT $r; wait $r; }
    grep -q "^Test Case.*started" results/$n.log && break; echo "$n 第 $i 次没能开始"
  done
  echo "== $n"; grep -hE "Test Case.*(passed|failed)|error: -|^SEAM|^LAND" results/$n.log | cut -c1-400
  [ $s = 0 ] || bad=1
}
if [ "$PART" = seam ]; then
  run seam 1 DialTests/testLettersTradeRowsAtTheSeam
  xcrun simctl spawn "$U" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
  xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
  run seam-calm 1 DialTests/testLettersTradeRowsAtTheSeam
else
  # 只取证：先安静着跑 30 遍，再占住处理器跑 30 遍。App 自己记按下、拖动、松手、点按。
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag.txt 2>&1 & l=$!
  for kind in quiet busy; do
    for i in 1 2 3; do
      rm -rf results/$kind.xcresult
      if [ $kind = busy ]; then ( until grep -q "^Test Case.*started" results/busy.log 2>/dev/null; do sleep 2; done; for n in 1 2 3; do yes > /dev/null & done; while [ ! -f results/busydone ]; do sleep 2; done; kill $(jobs -p) ) 2>/dev/null & fi
      xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/DialTests/testHoldOnF -test-iterations 30 -resultBundlePath results/$kind.xcresult CODE_SIGNING_ALLOWED=NO > results/$kind.log 2>&1
      grep -q "^Test Case.*started" results/$kind.log && break; echo "$kind 第 $i 次没能开始"
    done
    echo "== $PART $kind 过 $(grep -c "^Test Case.*passed" results/$kind.log) 没过 $(grep -c "^Test Case.*failed" results/$kind.log)"; grep -h "^LAND" results/$kind.log | sort | uniq -c
  done
  touch results/busydone; sleep 3; kill $l
fi
touch results/stop; wait $SHOTS
exit $bad
