#!/usr/bin/env bash
# 面对面中线（claude/midline-tests）。midline：MidlineUITests 11 条，每条一次。
# touch：只把 testDoubleTapGoesHome 连着跑 10 次，每次都重新打开 App，10 次都要过；少收一次松手的那种毛病是碰巧才有，没过的看 MIDLINE 那几行。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Slide|SplitRoll|KeyFan|KeyStage|FaceToFace|Midline" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
run() { # 名字 手机 哪几条
  local name=$1 u=$2 o=() t; shift 2; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$u" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" ${more[@]+"${more[@]}"} CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1 || bad=1
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
}
: > results/test.log; more=(); watch_hang results/test.log
want=0
case "$PART" in
midline) want=11; run midline "$U" MidlineUITests;;
touch) want=10; more=(-test-iterations 10); run touch "$U" MidlineUITests/testDoubleTapGoesHome;;
*) echo "没有这一份：$PART"; bad=1;;
esac
# 先打印结果，再打印现场：52886402065 里 pet、signup、max 的日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^MIDLINE|^ECHO|^SLIDE|^看的那句|^排版说的|^滚动位置|^松手|^叫它滑|^问停在哪|^ROLL|^PAGE|^SIGNUP|^FELT|^ARRIVE|^KEYS|^等了|秒时：|^手指真的|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-1500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
