#!/usr/bin/env bash
# 第八批（claude/batch-eight）。eight：刚删还能撤销的那条搜索里没有、录着时在别处被删又被关掉录音还在，和碰到这几处的老测试。
# ten：换了网络、刚接上又断，接着试 10 秒到点就停，和碰到重连的老测试；注册切去看邮件那条。tenbad：10 秒那几处改回原样再编，要没过，而且原因要对。
# eightbad：两处修正改回原样再编，要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = ten ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = eightbad ] || [ "$PART" = tenbad ]; then
  scripts/ci-eight-break.sh "${PART%bad}" || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel|PhoneZone|SidesCheck|TextCheck|SameDay|HistoryLibrary|HistorySearch|ArchiveSearch|RecordingPlayback|ReplayCheck|RecordCheck|HistoryView|BusyWait|LinkCheck|CallCheck" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in ten|tenbad|eight|eightbad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
ten) want=8; run ten $E/testChangingNetworksKeepsTheSentence $E/testRecordingGoesOnWhileOffline $E/testSlidingLinksOnlyForSpeech \
  $E/testWhatWasSaidBeforeACallIsKept $E/testLeavingWhileConnectingGoesOnAfterwards $E/testTheFirstPressOpensTheMicrophoneAtOnce $E/testLateSpeechAfterACallIsDropped \
  SignUpUITests/testLeavingForTheMailKeepsEverything || bad=1;;
tenbad) run tenbad $E/testChangingNetworksKeepsTheSentence $E/testRecordingGoesOnWhileOffline && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$3"; }; }
  why testChangingNetworksKeepsTheSentence "一直没网：10 秒到点就停 错" "不改的话，没网要等快 20 秒才提示"
  why testChangingNetworksKeepsTheSentence "一直没网：大约每秒一次 错" "不改的话，隔 3 到 5 秒才试一次"
  why testChangingNetworksKeepsTheSentence "卡在握手里：10 秒到点就停 错" "不改的话，卡在握手里到点不停"
  why testChangingNetworksKeepsTheSentence "卡在申请会话里：10 秒到点就停 错" "不改的话，卡在申请会话里到点不停"
  why testChangingNetworksKeepsTheSentence "一直写着正在连接 错" "不改的话，「正在连接」每试一次就灭一下"
  why testRecordingGoesOnWhileOffline "刚接上又断：先不提示 错" "不改的话，单向刚接上又断马上失败"
  for n in 断了：马上重接 接上了：声音一个不少 从头没网：马上提示; do
    grep -qE "^ECHO 说到一半换网络 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  for n in 没录音：20\ 秒后停下 没配好：马上提示 录着音：没停 录着音：还没停 停录音\ 20\ 秒后停下; do
    grep -qE "^ECHO 断网 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 2 ] || { bad=1; echo "== 对照不成立：该没过 2 条"; };;
eight) want=13; run eight ArchiveSearchUITests $E/testOneTalkIsOneRecord $E/testPlayingARecordingAndGoingBack \
  RowOpenUITests/testALateSwipeDoesNotDeleteTheJoinedRecording RowOpenUITests/testALateSwipeOnARowIsNotATap DuoUITests/testRecordingGoesOnAcrossTheSwitch \
  $I/testHistorySearchDetailAndUndoDelete $I/testArchiveMonthDayAndRecord $I/testArchiveRecordingPlayback $I/testRecordingIsIndependentAndSaved || bad=1;;
eightbad) run eightbad ArchiveSearchUITests/testARecordWaitingToBeDeletedIsNotFound $E/testOneTalkIsOneRecord && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  why() { grep -E "error: -.*$1\]" results/test.log | grep -qE "$2" && echo "== 对照成立：$3" || { bad=1; echo "== 对照不成立：$3"; }; }
  why testARecordWaitingToBeDeletedIsNotFound "还在等着删|等不到：只搜到另外一条" "不改的话，搜索页里还看得到刚删的那条"
  why testOneTalkIsOneRecord "录着时在别处删了，声音换到新的一条 错" "不改的话，声音文件还叫删掉的名字"
  why testOneTalkIsOneRecord "这时被关掉，再打开两段都在 错" "不改的话，再打开那段录音就没了"
  for n in 录完就有一条 第二段录音还是这一条 录音前后的都在，按说的先后 从第一句算起 换了语言另起一条 结束时存回这一条 存了就清屏 删了以后再说的另起一条; do
    grep -qE "^ECHO 一条记录 .*$n 对" results/test.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
  [ "$(grep -cE "Test Case.*failed" results/test.log)" = 2 ] || { bad=1; echo "== 对照不成立：该没过 2 条"; };;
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
