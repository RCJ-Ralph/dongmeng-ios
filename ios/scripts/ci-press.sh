#!/usr/bin/env bash
# 「登录」键一次触摸只震一下（53243783872 的 login2：点一次记到两下）。
# press：新写的两条都要过，正式包里不许有测试用的开关。pressbad：改回原来的写法，「动作先到」那条要没过，而且是因为震了两下；「挤在一起」那条只看真的先后，不算数。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
has() { find "$1" -path '*.app/*' -type f -exec env LC_ALL=C grep -la "按下的先后，只给测试看" {} + 2>/dev/null | wc -l | tr -d ' '; }
if [ "$PART" = press ]; then
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
  n=$(has release/Build/Products); echo "== 正式包里有先后记录的文件：$n"; [ "$n" = 0 ] || bad=1
else scripts/ci-press-break.sh || { echo "== 没换上，对照不算"; exit 1; }; fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Hand.swift|TapGuard|EmailLogin|EmailSignUp|PressOnce" | sed "s#$PWD/##" | sort -u | head -20
if [ "$PART" = press ]; then n=$(has build/Build/Products); echo "== 测试包里有先后记录的文件：$n"; [ "$n" -gt 0 ] || { bad=1; echo "== 查法不灵：测试包里本来该有"; }; fi
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
wake "$U"
: > results/test.log; watch_hang results/test.log
run() { # 名字 哪几条
  local name=$1 o=() t; shift; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1; local code=$?
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
  return $code
}
P=PressOnceUITests
if [ "$PART" = press ]; then
  want=2; run press $P/testActionFirstIsStillFeltOnce $P/testAJammedTapIsFeltOnce || bad=1
  grep -q "TEST EXECUTE SUCCEEDED" results/test.log || { bad=1; echo "== 测试程序没报成功"; }
else
  want=0; run pressbad $P/testActionFirstIsStillFeltOnce && { bad=1; echo "== 改回去也过了，对照不成立"; }
  f=$(grep -cE "Test Case.*failed" results/test.log); [ "$f" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条，实际 $f 条"; }
  if grep -E "error: -" results/test.log | grep -F '("2") is not equal to ("1")' | grep -q "一次触摸只震一下"; then echo "== 对照成立：改回去，点一次震了两下"; else bad=1; echo "== 对照不成立：没过的原因不对"; fi
  [ "$(grep -cE "error: -" results/test.log)" = 1 ] || { bad=1; echo "== 对照不成立：不止一处没过"; }
fi
{ grep -haE "^PRESS|^PAGE|Test Case.*(passed|failed)|error: -|Executed|TEST EXECUTE" results/test.log | cut -c1-1500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
f=$(grep -cE "^PAGE 备用 工具说点不到" results/test.log)
[ "$f" = 0 ] || { bad=1; echo "== 没点过头的手指判法用到了 $f 次，这一份先不算过，等 Ralph 定" >> results/summary.txt; }
if [ "$PART" = pressbad ]; then
  # 只看：老写法下，App 真的卡住时两处谁先到、震几下。过不过都不影响这一份。
  cp results/test.log results/test-break.log; : > results/jam.log
  command xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/$P/testAJammedTapIsFeltOnce CODE_SIGNING_ALLOWED=NO > results/jam.log 2>&1
  { echo "== 只看不判，老写法真的卡住时："; grep -haE "^PRESS|error: -" results/jam.log | cut -c1-800; } >> results/summary.txt
fi
cat results/summary.txt
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
