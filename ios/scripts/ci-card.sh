#!/usr/bin/env bash
# 翻译卡左滑（claude/batch-eight）。card：松手没送到、接在后面的点按不删卡，和左滑、快甩、按住再拖、点垃圾桶、翻日历的老测试；正式包编译。
# cardbad：不看这一条再编，新的那条要没过，而且原因要是「删掉了」。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = card ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = cardbad ]; then
  scripts/ci-card-break.sh card || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CardDeck|TouchGap|CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch|RecordingPlayback|ReplayCheck|RecordCheck|HistoryView|BusyWait|LinkCheck|CallCheck" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
run() { # 名字 哪几条
  local name=$1 o=() t; shift; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1; local code=$?
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
  return $code
}
# InteractionTests 拍图靠脚本在旁边代拍，漏了它第一张就等满 120 秒（52920594901）。
q=screenshots/.requests-0; mkdir -p "$q"; rm -f "$q/stop"
( while [ ! -f "$q/stop" ]; do for req in "$q"/*.req; do [ -e "$req" ] || continue; name=$(basename "$req" .req)
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && { rm -f "$req"; touch "$q/${name}.done"; }
  done; sleep 0.15; done ) & shooter=$!
: > results/test.log; watch_hang results/test.log
I=InteractionTests; want=0
D=CardTapUITests
case "$PART" in
card) want=7; run card $D/testATapAfterALostReleaseDoesNotDelete $D/testFastSwipeDeletesWhileThePhoneIsBusy $D/testHoldingThenDraggingSidewaysKeepsTheCard \
  $D/testOnlyARealTapOnTheBinDeletes $I/testFastSwipeDeletesCard $I/testFastSwipeShortOfLineKeepsCard $I/testSwipingMonthsDoesNotPickADay || bad=1
  for n in 松手没送到 一口气滑过线; do grep -qE "^DECK $n " results/test.log || { bad=1; echo "== 现场没打出来：$n"; }; done;;
cardbad) run cardbad $D/testATapAfterALostReleaseDoesNotDelete && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  grep -E "error: -.*testATapAfterALostReleaseDoesNotDelete\]" results/test.log | grep -qE '\("6"\) is not equal to \("7"\) - 接错的那一下不删' && echo "== 对照成立：不改的话，那一下把卡删掉了" || { bad=1; echo "== 对照不成立"; }
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条"; };;
*) echo "没有这一份：$PART"; bad=1;;
esac
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^DECK|^ECHO|^GLIDE|^PAGE|^SIGNUP|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
