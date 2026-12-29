#!/usr/bin/env bash
# 从菜单点开的记录、项目返回一次就回菜单：MenuBackTests，和改过、会碰到的老测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; core=0; SUITE=MenuBackTests
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
[ "$PART" = se ] && { T=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])"); U=$(xcrun simctl create small "iPhone SE (3rd generation)" "$T") || exit 1; xcrun simctl boot "$U"; }
xcrun simctl bootstatus "$U" -b >/dev/null
O=("-only-testing:LiveTransUITests/$SUITE" "-only-testing:LiveTransUITests/BatchTests/testPagesFromMenuGoBackToMenu")
for t in BackFromMenuRecordLandsOnItsDay CleanUpOpensArchiveHomeAfterARecord DoubleTappingBackLeavesOnePageInArchive DoubleTappingBackLeavesOnePageInProjects ProjectsBrowseDeleteAndCreate LeftoverLinesStayOutOfTheNextProject; do O+=("-only-testing:LiveTransUITests/InteractionTests/test$t"); done
# 老测试的 save() 靠脚本在沙箱外截图
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
for i in 1 2 3; do
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/back-$PART.mp4" > /dev/null 2>&1 & r=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  kill -INT $r; wait $r
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^(PUSH|VOICE)|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-500
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
touch results/stop; wait $SHOTS; rm -f results/stop
rm -rf results/*.xcresult
[ $core = 0 ] || exit $core
exit $bad
