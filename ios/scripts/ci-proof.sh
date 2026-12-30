#!/usr/bin/env bash
# 故意写坏两处，互不相干，编一次。一、快甩卡片：不让「按住」和「横滑」一起认（52775633971 以前就是这样），App 一卡就当成按住，快甩那条必须没过，记录里要有「拿起」。
# 二、键盘：关掉带输入框的一页时不先收键盘（2026-12-30 以前就是这样）。键盘的两条测试在它上面都必须没过，而且要是被「键盘先开始落，页面才走」拦下的。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots; F=App/Design/Keyboard.swift; T=LiveTransUITests; Q=testFastSwipeDeletesWhileThePhoneIsBusy
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/$1.log 2>&1; }
# 先只在这台测试机上把「卡住」的开关改狠：52814139323 写坏了快甩那条也照样过，因为光卡住，从来没有先当成按住（没有「拿起」）。
# 改的是测试包才有的开关和那条测试，不进提交。好的代码在它上面必须先过，每次都要有「拿起」；过了再写坏。
patch -p1 > results/patch.log <<'P' || { cat results/patch.log; echo "开关没改成，这一份证明不了什么"; exit 1; }
diff --git a/App/Views/Custom/CardDeck.swift b/App/Views/Custom/CardDeck.swift
index ac8a7f0..92cb506 100644
--- a/App/Views/Custom/CardDeck.swift
+++ b/App/Views/Custom/CardDeck.swift
@@ -459,7 +459,11 @@ private struct DeckTouch: UIViewRepresentable {
     func makeUIView(context: Context) -> UIView {
         let view = UIView()
         let hand = context.coordinator
+        #if DEBUG
+        let press = EarlyHold(target: hand, action: #selector(Coordinator.press))
+        #else
         let press = UILongPressGestureRecognizer(target: hand, action: #selector(Coordinator.press))
+        #endif
         press.minimumPressDuration = Self.hold
         press.allowableMovement = 8
         let pan = CardSwipe(target: hand, action: #selector(Coordinator.pan))
@@ -656,8 +660,17 @@ final class CardSwipe: UIPanGestureRecognizer {
 }
 
 #if DEBUG
+/// 只给界面测试用（`-LTDeckStall 0.5`）：手指一按下就先认成按住，和手机忙的时候计时器先响、滑动后送到是一个次序。
+/// 只让 App 卡住不够：醒来后系统先送触摸、后走计时器，不一定会先当成按住（52814139323 写坏了也照样过，52840017405 五次里第 2 次没有）。
+final class EarlyHold: UILongPressGestureRecognizer {
+    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
+        super.touchesBegan(touches, with: event)
+        if state == .possible, UserDefaults.standard.double(forKey: "LTDeckStall") >= minimumPressDuration { state = .began }
+    }
+}
+
 /// 只给界面测试看（`-LTDeckLog YES`）：卡叠上的手指被认成了什么，读屏元素 debug.deck，像「拿起@120 放下@131 滑@131 滑完-240@140」，毫秒。
-/// `-LTDeckStall 0.5`：手指一按下，App 先卡这么久再往下处理。
+/// `-LTDeckStall 0.5`：手指一按下，App 先卡这么久再往下处理，而且先当成按住（见 `EarlyHold`）。
 @MainActor final class DeckLog {
     private let spot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
     private var beats: [String] = []
diff --git a/UITests/CardTapUITests.swift b/UITests/CardTapUITests.swift
index 4e75011..1d4e09d 100644
--- a/UITests/CardTapUITests.swift
+++ b/UITests/CardTapUITests.swift
@@ -116,6 +116,8 @@ final class CardTapUITests: XCTestCase {
             let end = Date().addingTimeInterval(20)
             while cards.count != 7 - turn, Date() < end { Thread.sleep(forTimeInterval: 0.3) }
             XCTAssertEqual(cards.count, 7 - turn, "第 \(turn) 次甩掉：\(deck(app))")
+            // 没有先当成按住，就没有重现出要防的那种情况，过了也不算数。
+            XCTAssertEqual(deck(app).components(separatedBy: "拿起").count - 1, turn, "第 \(turn) 次要先当成按住：\(deck(app))")
             Thread.sleep(forTimeInterval: 1)
         }
         print("DECK 卡住时快甩 \(deck(app))")
P
b build-good || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b build-good; } || { grep "error:" results/build-good.log | sort -u | head -40; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; watch_hang results/good.log; bad0=0
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:$T/CardTapUITests/$Q" CODE_SIGNING_ALLOWED=NO > results/good.log 2>&1
watch_end
grep -hE "^DECK|Test Case.*(passed|failed)|error: -" results/good.log | cut -c1-600
grep -qE "Test Case.*$Q\]' passed" results/good.log && grep -q "TEST EXECUTE SUCCEEDED" results/good.log && echo "${Q}：好的代码过了，每次都先当成过按住" || { echo "${Q}：好的代码在改狠的开关上没过，先查这个（后面写坏的照样跑完，但这一份算没过）"; bad0=1; }
cp $F results/Keyboard.good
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
b build || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
# 上一次的看守已经停了，记录收好，重新开一个。
mkdir -p results/good; mv results/beat.txt results/load.txt results/good/; source scripts/ci-watch.sh; settle; watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:$T/EmailArrivalUITests/testKeyboardDropsAsThePageLeaves" "-only-testing:$T/KeyboardUITests" "-only-testing:$T/CardTapUITests/testFastSwipeDeletesWhileThePhoneIsBusy" "-only-testing:$T/RowOpenUITests/testALatePressOnARecordIsNotATap" "-only-testing:$T/RowOpenUITests/testALateSwipeOnARowIsNotATap" "-only-testing:$T/CardTapUITests/testOnlyARealTapOnTheBinDeletes" "-only-testing:$T/CardTapUITests/testALateSwipeOnTheCardsIsNotATap" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1
watch_end; bad=0
grep -hE "^KEYS|Test Case.*(passed|failed)|error: -" results/test.log | cut -c1-400
for t in testKeyboardDropsAsThePageLeaves testSearchClosesWithTheKeyboard; do
  grep -qE "Test Case.*$t\]' failed" results/test.log && grep -E "error: .*$t\]" results/test.log | grep -q "键盘先开始落，页面才走" && echo "${t}：写坏的被拦下了" || { echo "${t}：写坏的没被拦下，这条测试管不住"; bad=1; }
done
t=$Q
grep -qE "Test Case.*$t\]' failed" results/test.log && grep -E "error: .*$t\]" results/test.log | grep "甩掉" | grep -q "拿起" && echo "${t}：写坏的被拦下了，确实是当成了按住" || { echo "${t}：写坏的没照预想没过，原因要重查"; bad=1; }
for t in testALatePressOnARecordIsNotATap testALateSwipeOnARowIsNotATap testOnlyARealTapOnTheBinDeletes testALateSwipeOnTheCardsIsNotATap; do
  grep -qE "Test Case.*$t\]' failed" results/test.log && echo "（只记录）${t}：写坏的被拦下了" || echo "（只记录）${t}：写坏的没被拦下，这条测试管不住，还要改"
done
[ "${bad0:-0}" = 0 ] || bad=1
exit $bad
