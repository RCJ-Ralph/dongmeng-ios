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
  for kind in 正式 测试包; do
    extra=(); [ "$kind" = 测试包 ] && extra=(LT_EXTRA_CONDITIONS=PERF_PANEL)
    x build -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "release-$kind" CODE_SIGNING_REQUIRED=NO ${extra[@]+"${extra[@]}"} > "results/release-$kind.log" 2>&1 \
      && echo "== $kind 编译过了" || { bad=1; echo "== $kind 没编过"; grep "error:" "results/release-$kind.log" | sed "s#$PWD/##" | sort -u | head -40; continue; }
    n=$(find "release-$kind/Build/Products" -path '*.app/*' -type f -exec env LC_ALL=C grep -la "复制性能记录" {} + | wc -l | tr -d ' ')
    echo "== $kind 里有性能小窗的文件：$n"
    { [ "$kind" = 正式 ] && [ "$n" = 0 ]; } || { [ "$kind" = 测试包 ] && [ "$n" != 0 ]; } || { bad=1; echo "不对"; }
  done
  T=(HandUITests/testOpeningIsFeltOnce HandUITests/testNothingIsFeltUnderTheOpening HandUITests/testNewWordsUnderTheOpeningAreNotTyped HandUITests/testNewWordsAfterTheOpeningAreTyped PerfPanelUITests PayGuardUITests)
else
  T=(EmailArrivalUITests)
fi
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
O=(); for t in "${T[@]}"; do O+=("-only-testing:LiveTransUITests/$t"); done
watch_hang results/test.log
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/t.xcresult "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1 || bad=1
watch_end
grep -hE "^FELT|^ARRIVE|^HAND|^KEYS|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-900
grep -q "Test Case.*passed" results/test.log || { bad=1; echo "一条都没跑"; }
xcrun xcresulttool export attachments --path results/t.xcresult --output-path screenshots/shots > /dev/null 2>&1
rm -rf results/*.xcresult
exit $bad
