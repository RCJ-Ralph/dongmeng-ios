#!/usr/bin/env bash
# 八批合在一起复查（claude/batch-eight）。both：前一句断着时接着说不丢、断着时来电话不停，和碰到重连、来电话、换人说的老测试；正式包编译。
# bothbad：两处修正改回原样再编，要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = both ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = sidesbad ]; then
  scripts/ci-sides-break.sh || { echo "== 没拿掉，对照不算"; exit 1; }
fi
if [ "$PART" = bothbad ]; then
  scripts/ci-both-break.sh || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch|RecordingPlayback|ReplayCheck|RecordCheck|HistoryView|BusyWait|LinkCheck|CallCheck" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in both|bothbad|sidesbad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
E=EchoCheckUITests
case "$PART" in
both) want=8; run both $E/testChangingNetworksKeepsTheSentence $E/testRecordingGoesOnWhileOffline $E/testSlidingLinksOnlyForSpeech \
  $E/testWhatWasSaidBeforeACallIsKept $E/testBothSidesTalkingBackToBack $E/testLeavingWhileConnectingGoesOnAfterwards \
  $E/testTheFirstPressOpensTheMicrophoneAtOnce $E/testLateSpeechAfterACallIsDropped || bad=1;;
bothbad) run bothbad $E/testChangingNetworksKeepsTheSentence $E/testRecordingGoesOnWhileOffline && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$3"; }; }
  why testChangingNetworksKeepsTheSentence "断着时换人说：接着收、接着试 错" "不改的话，断着时对方一开口就被收掉"
  why testChangingNetworksKeepsTheSentence "断着时换人说：接上了两句都在 错" "不改的话，接上了也只剩一句"
  why testChangingNetworksKeepsTheSentence "断着时滑过去说：接着收、接着试 错" "不改的话，滑过去说也被收掉"
  why testChangingNetworksKeepsTheSentence "断着时滑过去说：一起停、只提示一次 错" "不改的话，提示两次"
  why testRecordingGoesOnWhileOffline "断着时来电话：挂断以后接着试 错" "不改的话，挂断以后马上说失败"
  why testRecordingGoesOnWhileOffline "打着电话又断：这一段还在 错" "不改的话，在电话里就说失败"
  for n in 断了：马上重接 接上了：声音一个不少 从头没网：马上提示 一直没网：10\ 秒到点就停 卡在握手里：10\ 秒到点就停 到点只提示一次; do
    grep -qE "^ECHO 说到一半换网络 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  for n in 没录音：20\ 秒后停下 刚接上又断：10\ 秒到点就停 又断一次还是同一个\ 10\ 秒 没配好：马上提示 录着音：还没停 停录音\ 20\ 秒后停下; do
    grep -qE "^ECHO 断网 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 2 ] || { bad=1; echo "== 对照不成立：该没过 2 条"; };;
sidesbad) run sidesbad $E/testBothSidesTalkingBackToBack && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  grep -E "error: -.*testBothSidesTalkingBackToBack\]" results/test.log | grep -q "没翻成：停下来就提示 错" && echo "== 对照成立：不改的话，没翻成的提示一闪就没了" || { bad=1; echo "== 对照不成立：没翻成：停下来就提示"; }
  for n in 抢着按：先按的接着收 抢着按：后按的松手不打断 马上换人：我那句照样送去翻 马上换人：归我这边 马上换人：对方接着收 锁着时换人：那句照样送去翻 字倒着到：照说的先后排 字倒着到：各归各边 没翻成：不打断正在说的 存档：三句都在 存档：各归各边 存档：语言没反; do
    grep -qE "^ECHO 两边挨着说 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条"; };;
*) echo "没有这一份：$PART"; bad=1;;
esac
touch "$q/stop"; wait "$shooter" || true; rm -rf "$q"
# 先打印结果，再打印现场：52886402065 里日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^GLIDE|^PAGE|^SIGNUP|^ROLL|^KEYS|^等了|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-2500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
