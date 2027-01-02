#!/usr/bin/env bash
# 下一批的小测试。login：登录这一路全部；extras：开屏的震动、性能小窗、花钱的两件，外加两种正式包各编一次。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
x() { xcodebuild "$@" -project LiveTrans.xcodeproj -scheme LiveTrans CODE_SIGNING_ALLOWED=NO; }
b() { x build-for-testing -configuration Debug -destination "id=$U" -derivedDataPath build > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 测试用的编译过了"
if [ "$PART" = extras ]; then
  # 正式包里不许有性能小窗；打测试包加上条件才有。找的是长一点的字，太短的字程序里不单独存。
  # 只给界面测试记的四样：进邮箱页那几步（KeyboardLog）、光标是谁收走的（CaretTrace）、按下的先后（Hand）、登录页的现场（PageProbe）。
  # 两种正式包都不许有；测试用的那个里四样都要找得到，不然等于没查。只看 App 自己，不看测试程序。结果另存一份 results/marks.txt。
  MARKS=("按下通过邮箱继续" "caret-watch-for-tests" "按下的先后，只给测试看" "还没露出主页")
  say() { echo "$*" | tee -a results/marks.txt; }
  has() { find "$1" -path '*/LiveTrans.app/*' -type f -exec env LC_ALL=C grep -la "$2" {} + | wc -l | tr -d ' '; }
  for k in "${MARKS[@]}"; do n=$(has build/Build/Products "$k"); say "== 测试用的里有「${k}」的文件：$n"; [ "$n" != 0 ] || { bad=1; say "不对：找不到，查法没用"; }; done
  for kind in 正式 测试包; do
    extra=(); [ "$kind" = 测试包 ] && extra=(LT_EXTRA_CONDITIONS=PERF_PANEL)
    x build -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "release-$kind" CODE_SIGNING_REQUIRED=NO ${extra[@]+"${extra[@]}"} > "results/release-$kind.log" 2>&1 \
      && say "== $kind 编译过了" || { bad=1; say "== $kind 没编过"; grep "error:" "results/release-$kind.log" | sed "s#$PWD/##" | sort -u | head -40; continue; }
    n=$(has "release-$kind/Build/Products" "复制性能记录"); say "== $kind 里有性能小窗的文件：$n"
    for k in "${MARKS[@]}"; do m=$(has "release-$kind/Build/Products" "$k"); say "== $kind 里有「${k}」的文件：$m"; [ "$m" = 0 ] || { bad=1; say "不对：$kind 里不该有"; }; done
    { [ "$kind" = 正式 ] && [ "$n" = 0 ]; } || { [ "$kind" = 测试包 ] && [ "$n" != 0 ]; } || { bad=1; say "不对：$kind 里的性能小窗"; }
  done
  want=12
  T=(HandUITests/testOpeningIsFeltOnce HandUITests/testNothingIsFeltUnderTheOpening HandUITests/testNewWordsUnderTheOpeningAreNotTyped HandUITests/testNewWordsAfterTheOpeningAreTyped HandUITests/testOpeningDoesNotWaitForTheDictionary PerfPanelUITests PayGuardUITests)
else
  want=17
  T=(EmailArrivalUITests)
fi
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; quiet
O=(); for t in "${T[@]}"; do O+=("-only-testing:LiveTransUITests/$t"); done
watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/t.xcresult "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1 || bad=1
watch_end
grep -hE "^FELT|^ARRIVE|^HAND|^KEYS|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-900
n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; [ "$n" = "$want" ] || bad=1
xcrun xcresulttool export attachments --path results/t.xcresult --output-path screenshots/shots > /dev/null 2>&1
if [ "$PART" = extras ]; then
  # 把「不等分词」去掉再跑那一条：要没过，才说明它真的抓得到。改的只是测试机上的这一份。
  M=App/Views/ModeSwitch/ModeStage.swift; cp "$M" results/ModeStage.good
  perl -pi -e 's/guard isCovered, stillFrames == nil else \{/guard isCovered, stillFrames == 1 else {/' "$M"
  if cmp -s "$M" results/ModeStage.good; then bad=1; echo "== 写坏的那一句没换上"
  elif ! b; then bad=1; echo "== 写坏的没编过"; grep "error:" results/build.log | sort -u | head -20
  else
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/broken.xcresult -only-testing:LiveTransUITests/HandUITests/testOpeningDoesNotWaitForTheDictionary CODE_SIGNING_ALLOWED=NO > results/broken.log 2>&1
    grep -hE "Test Case.*(passed|failed)|error: -" results/broken.log | cut -c1-400 | sed 's/^/写坏的：/'
    grep -qE "testOpeningDoesNotWaitForTheDictionary.*failed" results/broken.log && echo "== 写坏的没过，对了" || { bad=1; echo "== 写坏的也过了，这条测试抓不到"; }
  fi
  cp results/ModeStage.good "$M"
fi
rm -rf results/*.xcresult
exit $bad
