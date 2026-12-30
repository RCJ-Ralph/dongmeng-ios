#!/usr/bin/env bash
# 故意写坏一份：关掉带输入框的一页时不先收键盘（2026-12-30 以前就是这样）。键盘的两条测试在它上面都必须没过，而且要是被「键盘先开始落，页面才走」拦下的。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Design/Keyboard.swift; T=LiveTransUITests; cp $F results/Keyboard.good
perl -0pi -e 's/        drop\(\)\n        #if DEBUG\n        if isControl \{\n/        #if DEBUG\n        if isControl {\n            drop()\n/' $F
cmp -s $F results/Keyboard.good && { echo "没写坏成，这一份证明不了什么"; exit 1; }
diff results/Keyboard.good $F
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:$T/EmailArrivalUITests/testKeyboardDropsAsThePageLeaves" "-only-testing:$T/KeyboardUITests" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1
watch_end; bad=0
grep -hE "^KEYS|Test Case.*(passed|failed)|error: -" results/test.log | cut -c1-400
for t in testKeyboardDropsAsThePageLeaves testSearchClosesWithTheKeyboard; do
  grep -qE "Test Case.*$t\]' failed" results/test.log && grep -E "error: .*$t\]" results/test.log | grep -q "键盘先开始落，页面才走" && echo "$t：写坏的被拦下了" || { echo "$t：写坏的没被拦下，这条测试管不住"; bad=1; }
done
exit $bad
