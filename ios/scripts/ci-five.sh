#!/usr/bin/env bash
# 五处修正并在一起（claude/leave-clean）：滑的途中又甩一下不拽回去、验证码的回应丢了也能填、说到一半换网络不丢话、单向念到一半拔耳机马上停、删完就退出登录也删得掉。
# signup 注册页全部；switch 换账户，和原来那份一样，加删完就退出那三条；link 说话、断线那一类全部；roll 单向和面对面滑字幕，加耳机小圆全部；
# bad 先编一次正式包，再拿掉 App 里用到修正的五行，6 条都要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = bad ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
  scripts/ci-five-break.sh ui || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "SplitRoll|SoloSubtitles|FaceToFace|EmailSignUp|TestServer|CallCheck|ThroughCheck|AudioIO|AppModel|LaunchFlow|History" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 只有真开话筒的两份先给权限，和以前一样。
case "$PART" in link|bad) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
I=InteractionTests; M=MidlineUITests; want=0
LOST=SignUpUITests/testLostAnswerStillReachesTheCode; MOVE=EchoCheckUITests/testChangingNetworksKeepsTheSentence
PULL=EchoCheckUITests/testOneWayListensWhileSpeaking; LEAVE=LeaveUITests/testSigningOutStillDeletesFromTheCloud
case "$PART" in
signup) want=23; run signup SignUpUITests || bad=1;;
switch) want=23; run switch SwitchAccountUITests $I/testReloginKeepsUnsavedFaceLines $I/testReloginKeepsUnsavedSoloLines $I/testLoginPageAndEmail \
  $I/testLoginPageKeepsMovingAfterQuickReturn $I/testSigningOutShowsLoginPage $I/testEmailLoginReturnKeyMovesToPassword \
  $LEAVE $I/testSignOutCountsLinesStillOnScreen MenuBackTests/testDeletingGoesBackToMenu || bad=1;;
link) want=17; run link EchoCheckUITests || bad=1;;
roll) want=27; run roll GlideFinishUITests $I/testFaceToFacePositionBarsAreIndependent $I/testLastSentenceRestsInTheSamePlace $I/testLongSentenceRestsAtItsEnd \
  $I/testLongSentenceStaysWhereTheFingerStopped $I/testFaceToFaceNewSentenceWhileLookingBack $I/testFlickingSubtitlesNeverHangs $I/testFocusFromZoomKey $I/testHoldAndPushEntersFocus \
  $I/testSoloPositionBar $I/testSoloNewSentenceWhileLookingBack $I/testSoloNewSentenceUnderFinger $I/testSoloNewSentenceWhileScrubbing $I/testSoloFocus \
  $M/testOtherGesturesStillWork $M/testFocusRemembersThePlace HeadphoneUITests || bad=1;;
bad) run bad $LOST $MOVE $PULL $LEAVE GlideFinishUITests && { bad=1; echo "== 拿掉修正也全过"; }
  failed() { # 哪条 为什么
    grep -qE "Test Case.*${1#*/}\]' failed" results/test.log && grep -E "error: -.*${1#*/}\]" results/test.log | grep -qE "$2" && echo "== 对照 ${1#*/}：没过，原因对" || { bad=1; echo "== 对照 ${1#*/}：没照预想没过"; }
  }
  failed $LOST "到填验证码那屏"
  failed $MOVE "断了：马上重接 对.*还没接上：接着试 错"
  failed $PULL "念到一半拔耳机：马上停 错"
  failed $LEAVE "等不到：云端收到这次删除"
  failed GlideFinishUITests/testFaceToFaceFlickIsNotPulledBack "第二下甩走了，不能又回到原来那句"
  failed GlideFinishUITests/testSoloFlickIsNotPulledBack "第二下甩走了，不能又回到原来那句";;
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
