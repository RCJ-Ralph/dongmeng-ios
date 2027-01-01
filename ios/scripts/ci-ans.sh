#!/usr/bin/env bash
# switch、bad：甲的推送还在路上时乙登录进来，甲的句子不能送到乙的账户里（claude/sync-owner）。
# press、pressbad：面对面第一次按下当场去开话筒；单向正在连接时离开，回来接着连（claude/press-open）。
# switch 里加：没网时打开的几页回来自己取好、跟花钱有关的、统计和用量页等数据时的样子、分享会话；pressbad 里加第五批的四条对照（claude/old-answers）。
# 两份 bad 先拿掉修正再编，各自那几条都要没过，而且原因要对。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
if [ "$PART" = switch ]; then
  # 正式包不带测试用的那些开关，要单独编一次才知道编不编得过。用的是没拿掉修正的代码。
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
fi
if [ "$PART" = bad ] || [ "$PART" = pressbad ]; then
  K=core; [ "$PART" = bad ] || K=ui
  scripts/ci-ans-break.sh $K || { echo "== 没拿掉，对照不算"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "CloudAPI|HistorySync|HistoryAPI|HistoryStore|TestServer|AudioIO|FaceToFaceSession|TranslationController|MicTiming|PressCheck|LeaveCheck|PlansCheck|PagesCheck|SubscriptionStore|RetriesWhenBack|AccountCenter|UsageStats|UsageLang|PlansView|AudioRecorder|TranslationPreferences|AppModel" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
# 真开话筒的两份先给权限。
case "$PART" in press*) xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";; esac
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
I=InteractionTests; want=0; LATE=SwitchAccountUITests/testALateAnswerDoesNotSendTheOldSentencesToTheNewAccount
case "$PART" in
switch) want=34; run switch SwitchAccountUITests LeaveUITests/testSigningOutStillDeletesFromTheCloud $I/testReloginKeepsUnsavedFaceLines \
  $I/testReloginKeepsUnsavedSoloLines $I/testSigningOutShowsLoginPage $I/testSignOutCountsLinesStillOnScreen ComeBackUITests PayGuardUITests $I/testStatsKeepOldWeekUntilTheNewOneArrives \
  $I/testStatsFlippingTwoWeeksDoesNotMix $I/testStatsDropOldNumbersWhenTheWeekFails $I/testStatsKeepOldHourScaleUntilTheNewDayArrives \
  $I/testUsageKeepsItsPlaceWhileLoading $I/testUsageFollowsTheRate $I/testMenuHoldRenamesAndDeletes || bad=1;;
bad) run bad $LATE && { bad=1; echo "== 拿掉核对也过了，对照不成立"; }
  if grep -qE "Test Case.*${LATE#*/}\]' failed" results/test.log && grep -E "error: -.*${LATE#*/}\]" results/test.log | grep -q "乙收到3句.*甲的句子没有送到乙的名下"; then echo "== 对照成立：不核对，甲的 3 句送到了乙的名下"
  else bad=1; echo "== 对照不成立：没照预想没过"; fi;;
press) want=21; L=(); for t in $(grep -oE "func test[A-Za-z]+" UITests/EchoCheckUITests.swift | cut -c6- | grep -v testHowOftenTheEngineStops); do L+=("EchoCheckUITests/$t"); done
  run press "${L[@]}" || bad=1;;
pressbad) P=testTheFirstPressOpensTheMicrophoneAtOnce; Q=testLeavingWhileConnectingGoesOnAfterwards
  X=testRestoringStaysWithWhoeverAsked; Y=testOneStuckAnswerDoesNotHoldTheRest; V=testProfileFillsInAfterComingBack; Z=testStatsFillInAfterComingBack
  run pressbad EchoCheckUITests/$P EchoCheckUITests/$Q EchoCheckUITests/$X EchoCheckUITests/$Y ComeBackUITests && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  grep -E "error: -.*$P\]" results/test.log | grep -q "一按下就去开话筒 错" && echo "== 对照成立：不改的话，按下时话筒没有当场去开" || { bad=1; echo "== 对照不成立：$P"; }
  grep -E "error: -.*$Q\]" results/test.log | grep -q "回来还在连，没说失败 错" && echo "== 对照成立：不改的话，回来就说失败" || { bad=1; echo "== 对照不成立：$Q"; }
  grep -E "error: -.*$X\]" results/test.log | grep "甲的购买没有交给乙 错" | grep -q "换人后键马上能点 错" && echo "== 对照成立：不改的话，甲的购买交到了乙的名下" || { bad=1; echo "== 对照不成立：$X"; }
  grep -E "error: -.*$Y\]" results/test.log | grep "一个卡住，套餐照样出来 错" | grep -q "半截的清掉了 错" && echo "== 对照成立：不改的话，一个卡住别的也不出来，半截文件还在" || { bad=1; echo "== 对照不成立：$Y"; }
  grep -E "error: -.*$V\]" results/test.log | grep -q "回来以后自己取好" && echo "== 对照成立：不改的话，个人资料回来还是空的" || { bad=1; echo "== 对照不成立：$V"; }
  grep -E "error: -.*$Z\]" results/test.log | grep -q "统计页回来以后自己取好" && echo "== 对照成立：不改的话，统计页回来还是空的" || { bad=1; echo "== 对照不成立：$Z"; }
  [ "$(grep -cE "Test Case.*passed" results/test.log)" = 0 ] && [ "$(grep -cE "Test Case.*failed" results/test.log)" = 6 ] || { bad=1; echo "== 对照不成立：该 6 条都没过"; };;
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
