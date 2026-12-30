#!/usr/bin/env bash
# 故意写坏两处，互不相干，编一次。一、快甩卡片：不让「按住」和「横滑」一起认（52775633971 以前就是这样），App 一卡就当成按住，快甩那条必须没过，记录里要有「拿起」。
# 二、键盘：关掉带输入框的一页时不先收键盘（2026-12-30 以前就是这样）。键盘的两条测试在它上面都必须没过，而且要是被「键盘先开始落，页面才走」拦下的。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Design/Keyboard.swift; T=LiveTransUITests; cp $F results/Keyboard.good
perl -0pi -e 's/        drop\(\)\n        #if DEBUG\n        if isControl \{\n/        #if DEBUG\n        if isControl {\n            drop()\n/' $F
cmp -s $F results/Keyboard.good && { echo "没写坏成，这一份证明不了什么"; exit 1; }
diff results/Keyboard.good $F
D=App/Views/Custom/CardDeck.swift; cp $D results/CardDeck.good
perl -pi -e 's/ \|\| \(gesture as\? CardSwipe\)\?\.hold === other//' $D
cmp -s $D results/CardDeck.good && { echo "卡叠没写坏成，这一份证明不了什么"; exit 1; }
diff results/CardDeck.good $D
# 三、只记录，不算过没过：不核对是不是真的点，下面这几条测试拦不拦得下。规矩本身由核心包的 TapCheckTests 管。
H=Packages/LiveTransCore/Sources/LiveTransCore/TapCheck.swift; cp $H results/TapCheck.good; perl -pi -e 's/        return way <= Self\.slop .*/        return true/' $H
cmp -s $H results/TapCheck.good && { echo "点的规矩没写坏成，这一份证明不了什么"; exit 1; }
diff results/TapCheck.good $H
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:$T/EmailArrivalUITests/testKeyboardDropsAsThePageLeaves" "-only-testing:$T/KeyboardUITests" "-only-testing:$T/CardTapUITests/testFastSwipeDeletesWhileThePhoneIsBusy" "-only-testing:$T/RowOpenUITests/testALatePressOnARecordIsNotATap" "-only-testing:$T/RowOpenUITests/testALateSwipeOnARowIsNotATap" "-only-testing:$T/CardTapUITests/testOnlyARealTapOnTheBinDeletes" "-only-testing:$T/CardTapUITests/testALateSwipeOnTheCardsIsNotATap" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1
watch_end; bad=0
grep -hE "^KEYS|Test Case.*(passed|failed)|error: -" results/test.log | cut -c1-400
for t in testKeyboardDropsAsThePageLeaves testSearchClosesWithTheKeyboard; do
  grep -qE "Test Case.*$t\]' failed" results/test.log && grep -E "error: .*$t\]" results/test.log | grep -q "键盘先开始落，页面才走" && echo "$t：写坏的被拦下了" || { echo "$t：写坏的没被拦下，这条测试管不住"; bad=1; }
done
t=testFastSwipeDeletesWhileThePhoneIsBusy
grep -qE "Test Case.*$t\]' failed" results/test.log && grep -E "error: .*$t\]" results/test.log | grep "甩掉" | grep -q "拿起" && echo "$t：写坏的被拦下了，确实是当成了按住" || { echo "$t：写坏的没照预想没过，原因要重查"; bad=1; }
for t in testALatePressOnARecordIsNotATap testALateSwipeOnARowIsNotATap testOnlyARealTapOnTheBinDeletes testALateSwipeOnTheCardsIsNotATap; do
  grep -qE "Test Case.*$t\]' failed" results/test.log && echo "（只记录）$t：写坏的被拦下了" || echo "（只记录）$t：写坏的没被拦下，这条测试管不住，还要改"
done
exit $bad
