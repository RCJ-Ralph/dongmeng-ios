#!/usr/bin/env bash
# 开屏乱震、长按项目、返回键盘：同一套测试，先在没改的 App 上跑，再在改好的 App 上跑两遍。改好的要全过；没改的，该没过的四条要真的没过。存档搜索的叉只量：改好的那份先用一个备选的改法（open-new），量了再定。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results screenshots
F="App/Views/MainView.swift App/Views/ModeSwitch/ModeStage.swift App/Design/RowOpen.swift App/Views/Menu/SideMenu.swift App/Views/EmailLoginView.swift"
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$1" CODE_SIGNING_ALLOWED=NO > "results/build-$1.log" 2>&1; }
cp scripts/open-new/ArchiveSearchView.swift results/ArchiveSearchView.candidate; cp App/History/ArchiveSearchView.swift results/ArchiveSearchView.now
cp scripts/open-new/ArchiveSearchView.swift App/History/ArchiveSearchView.swift
b new || { xcodebuild -downloadComponent MetalToolchain > /dev/null 2>&1; b new; } || { grep "error:" results/build-new.log | sort -u | head -40; exit 1; }
cp results/ArchiveSearchView.now App/History/ArchiveSearchView.swift
for f in $F; do cp "$f" "results/$(basename "$f").new"; cp "scripts/open-old/$(basename "$f")" "$f"; done
b old || { grep "error:" results/build-old.log | sort -u | head -40; exit 1; }
for f in $F; do cp "results/$(basename "$f").new" "$f"; done
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
T=LiveTransUITests; H=$T/HandUITests; R=$T/RowOpenUITests; K=$T/EmailArrivalUITests/testKeyboardDropsAsThePageLeaves
t() { local v=$1 n=$2; shift 2; local o=(); for x in "$@"; do o+=("-only-testing:$x"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath "build-$v" "${o[@]}" CODE_SIGNING_ALLOWED=NO > "results/$n.log" 2>&1; echo "== ${n} 退出 $?"
  grep -hE "HAND 开|LOGIN|KEYS|PROBE|EDGE debug.row|EDGE .*松手到|Test Case.*(passed|failed)|error: -" "results/$n.log" | cut -c1-900; }
N="$H/testOpeningIsFeltOnce $H/testNothingIsFeltUnderTheOpening $H/testNewWordsUnderTheOpeningAreNotTyped $H/testNewWordsAfterTheOpeningAreTyped"
t old old $N $R/testALatePressIsNotATap $K $T/LaunchProbe $T/KeyboardProbe
t new new1 $N $R $K $T/LaunchProbe $T/KeyboardProbe
t new new2 $N $R $K
bad=0
for n in testNothingIsFeltUnderTheOpening testNewWordsUnderTheOpeningAreNotTyped testALatePressIsNotATap testKeyboardDropsAsThePageLeaves; do grep -qE "Test Case.*${n}\]' failed" results/old.log || { echo "改前 ${n} 没有没过：这条测试管不住"; bad=1; }; done
for l in new1 new2; do c=$(grep -cE "Test Case.*(HandUITests|RowOpenUITests|EmailArrivalUITests).*passed" "results/$l.log"); echo "${l} 过了 ${c} 条"; [ "$c" = 14 ] || bad=1; done
exit $bad
