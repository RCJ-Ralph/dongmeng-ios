#!/usr/bin/env bash
# 面对面滑一滑就专注，第 1 步小试验。slide：新的 4 条；midline、old：不带开关时原来的行为不能变，挑拉中线、进出专注、滑字幕的老测试，分两台跑。每条只跑一次。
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
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$u" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1 || bad=1
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
}
: > results/test.log; watch_hang results/test.log
want=0
case "$PART" in
slide) want=5; run slide "$U" SlideFocusUITests;;
why) want=2
  # 另一台机器，只查慢在哪：每次手指一动，记 15 秒 App 主线程停在哪一行。取样自己会拖慢画面，所以这台的帧数不拿来比。
  ( n=0; seen=0
    while [ ! -f results/watch-stop ] && [ $n -lt 8 ]; do
      now=$(grep -c "Synthesize event" results/test.log 2>/dev/null || true)
      if [ "${now:-0}" -gt "$seen" ]; then
        seen=$now; n=$((n + 1)); p=$(pgrep -x LiveTrans | tail -1 || true)
        { date -u +%T; grep -oE "Test Case.*started" results/test.log | tail -1; } > "results/why-$n.txt"
        [ -n "$p" ] && sample "$p" 15 10 -mayDie >> "results/why-$n.txt" 2>&1 || true
      fi
      sleep 0.3
    done ) & whyer=$!
  run why "$U" SlideFocusUITests/testPlainScrollForComparison SlideFocusUITests/testTextStaysUnderTheFinger
  # 53008272611：测试工具自己没启动起来（等辅助功能加载超时），两条一条都没开始。只有这种情况、而且只在这台取样的，再开一次；哪条开始过就不再来。
  if ! grep -q "Test Case.*started" results/test.log && grep -q "failed to initialize for UI testing" results/test.log; then
    echo "== 测试工具没启动起来，一条都没开始，再开一次"; bad=0
    run why2 "$U" SlideFocusUITests/testPlainScrollForComparison SlideFocusUITests/testTextStaysUnderTheFinger
  fi
  touch results/watch-stop; wait "$whyer" || true
  grep -c "Call graph" results/why-*.txt | sed 's/^/== 取样 /';;
flick) want=1; run flick "$U" SlideFlickUITests;;
midline) want=11; run midline "$U" MidlineUITests;;
old) want=5
  q=screenshots/.requests-0; mkdir -p "$q"; rm -f "$q/stop"
  ( while [ ! -f "$q/stop" ]; do for req in "$q"/*.req; do [ -e "$req" ] || continue; name=$(basename "$req" .req)
      xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && { rm -f "$req"; touch "$q/${name}.done"; }
    done; sleep 0.15; done ) & shooter=$!
  I=InteractionTests; run old "$U" $I/testFocusFromZoomKey $I/testHoldAndPushEntersFocus $I/testLongSentenceStaysWhereTheFingerStopped $I/testFaceToFaceNewSentenceWhileLookingBack $I/testSoloFocus
  touch "$q/stop"; wait "$shooter" || true; rm -rf "$q";;
esac
# 先打印结果，再打印现场：52886402065 里 pet、signup、max 的日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^SLIDE|^ROLL|^PAGE|^SIGNUP|^FELT|^ARRIVE|^KEYS|^等了|秒时：|^手指真的|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-1500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
