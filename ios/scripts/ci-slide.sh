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
  # 只查慢在哪：每条测试第一次手指动（慢推）时，记 15 秒 App 主线程停在哪一行。取样自己会拖慢画面，所以这台的帧数不拿来比。
  # 53017250634 里 sample 写出来的是空的，还整理了四分多钟，后面几下全错过；原因没查清。所以改用管理员权限取，再让 spindump 同时取一份；两条分开跑，等上一条整理完再跑下一条。
  take() { # 名字 从第几次手指动开始数
    local k=0 p
    while [ "$(grep -c "Synthesize event" results/test.log 2>/dev/null || true)" -le "$2" ]; do [ -f "results/why-stop-$1" ] && return; [ $((k += 1)) -gt 3000 ] && return; sleep 0.2; done
    p=$(pgrep -x LiveTrans | tail -1 || true); [ -n "$p" ] || { echo "== 取样 $1：找不到 App"; return; }
    sudo -n sample "$p" 15 10 -file "$PWD/results/why-$1-sample.txt" > "results/why-$1-sample.log" 2>&1 & local a=$!
    sudo -n spindump "$p" 15 10 -onlyTarget -o "$PWD/results/why-$1-spindump.txt" > "results/why-$1-spindump.log" 2>&1 & local c=$!
    wait $a $c || true
  }
  for each in fall:testTextStaysUnderTheFinger plain:testPlainScrollForComparison; do
    n=${each%%:*}; seen=$(grep -c "Synthesize event" results/test.log || true)
    take "$n" "${seen:-0}" & taker=$!
    run "why-$n" "$U" "SlideFocusUITests/${each#*:}"
    if ! grep -q "Test Case.*started" results/test.log && grep -q "failed to initialize for UI testing" results/test.log; then
      # 53008272611：测试工具自己没启动起来，一条都没开始。只有这种情况、而且只在这台取样的，再开一次。
      echo "== 测试工具没启动起来，一条都没开始，再开一次"; bad=0; run "why-$n-2" "$U" "SlideFocusUITests/${each#*:}"
    fi
    touch "results/why-stop-$n"; wait "$taker" || true
    sudo -n chmod a+r results/why-"$n"-* 2>/dev/null || true
    # 真有调用记录才算取到，只有标题不算。
    x=$(grep -cE "^ +[+!:| ]*[0-9]+ .*\(in " "results/why-$n-sample.txt" 2>/dev/null || true); y=$(grep -cE "^ +\*?[0-9]+ +.*\(.* \+ [0-9]+\)" "results/why-$n-spindump.txt" 2>/dev/null || true)
    echo "== 取样 $n：sample ${x:-0} 行，spindump ${y:-0} 行"; tail -3 "results/why-$n-sample.log" "results/why-$n-spindump.log" 2>/dev/null
    [ "${x:-0}" -gt 0 ] || [ "${y:-0}" -gt 0 ] || { echo "== 取样 $n 是空的，算没过"; bad=1; }
  done;;
flick) want=1; run flick "$U" SlideFlickUITests;;
fresh-far) want=1; run fresh-far "$U" SlideFreshUITests/testFarSideTurnsOnTheFirstDrag;;
fresh-flick) want=1; run fresh-flick "$U" SlideFreshUITests/testFirstFlicksStopWhereTheyWereGoing;;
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
