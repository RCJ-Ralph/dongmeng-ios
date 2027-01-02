#!/usr/bin/env bash
# 跳鼠进登录页的小测试。login：登录这一路原来的全部；pet：跳鼠自己的全部；signup：注册页甲的全部；switch：换账户登录、重新登录、登录页进出邮箱页（2027-01-01 打开新邮箱页以后也要走一遍）；solo：单向点回旧记录、拿掉详情键以后的状态胶囊；late：回到登录页打开 40 次，查偶尔点不到；shots、signshots：截几种样子；se、max：小屏、大屏上键盘弹着时框和键完整、报错那行的位置；
# dim：「登录」键为什么比小样暗。每条只跑一次。
# 52860728584 的 look 和 dim 两台测试机跑到一半失联，日志一起没了：look 拆成三份，每台少做一点；都等电脑稳了再开模拟器。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
if [ "$PART" = dim ]; then
  # 同一个 App 用启动参数换三种写法，同一屏各拍一次，回来量像素。只改这台测试机上的这一份，只编一次。
  # new 现在的代码；old 不能点时也用系统的 .plain；free 也是 .plain，只是不告诉系统它不能点。old 暗、free 不暗，就是系统压淡的。
  E=App/Views/EmailLoginView.swift; cp $E results/EmailLogin.new
  perl -pi -e 's/if isEnabled \{ Button\(configuration\)/if isEnabled || UserDefaults.standard.string(forKey: "LTDim") != nil { Button(configuration)/; s/\.disabled\(!canSubmit && !busy\)/.disabled(!canSubmit && !busy && UserDefaults.standard.string(forKey: "LTDim") != "free")/' $E
  diff results/EmailLogin.new $E; [ "$(diff results/EmailLogin.new $E | grep -c '^>')" = 2 ] || { echo "没改成两处"; exit 1; }
fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Jerboa|LoginField|EmailLogin|EmailSignUp|LaunchFlow|LaunchStage" | sed "s#$PWD/##" | sort -u | head -20
source scripts/ci-watch.sh; settle
case "$PART" in se|max) ;; *) xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet;; esac
if [ "$PART" = dim ]; then
  APP=build/Build/Products/Debug-iphonesimulator/LiveTrans.app; xcrun simctl install "$U" "$APP"
  for k in new old free; do
    xcrun simctl terminate "$U" com.livetrans.ios 2>/dev/null
    d="$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/tmp/drawn"; rm -f "$d"
    more=(); [ $k = new ] || more=(-LTDim $k)
    xcrun simctl launch "$U" com.livetrans.ios -LTScreen email -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN -LTDrawn ${more[@]+"${more[@]}"} >/dev/null
    for _ in $(seq 1 300); do [ -f "$d" ] && break; sleep 0.2; done; [ -f "$d" ] || { echo "$k 没打开"; bad=1; continue; }; sleep 3
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/dim-$k.png" >/dev/null 2>&1 && echo "截图 $k" || { echo "$k 没拍成"; bad=1; }
  done
  watch_end; exit $bad
fi
if [ "$PART" = shots ] || [ "$PART" = signshots ]; then
  APP=build/Build/Products/Debug-iphonesimulator/LiveTrans.app; xcrun simctl install "$U" "$APP"
  xcrun simctl status_bar "$U" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  list="welcome email email-name email-cover email-peek email-wrong email-busy email-wait email-sleep email-tail-at-100 email-tail-at-300 email-tail-at-450 email-tail-at-600 email-tail-at-900 email-at-180 email-at-480"
  [ "$PART" = shots ] || list="signup signup-email signup-typo signup-unfinished signup-unsent signup-code signup-wait signup-offline signup-wrong signup-spent signup-proof signup-proof-wrong signup-password signup-password-wrong signup-split-100 signup-split-200 signup-split-280 signup-split-450"
  for s in $list; do
    xcrun simctl terminate "$U" com.livetrans.ios 2>/dev/null
    d="$(xcrun simctl get_app_container "$U" com.livetrans.ios data)/tmp/drawn"; rm -f "$d"
    xcrun simctl launch "$U" com.livetrans.ios -LTScreen "$s" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN -LTDrawn >/dev/null
    for _ in $(seq 1 200); do [ -f "$d" ] && break; sleep 0.2; done; sleep 3
    xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$s.png" >/dev/null 2>&1 && echo "截图 $s" || { echo "$s 没拍成"; bad=1; }
  done
  watch_end; exit $bad
fi
run() { # 名字 手机 哪几条
  local name=$1 u=$2 o=() t; shift 2; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$u" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1 || bad=1
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
}
case "$PART" in se|max) ;; *) wake "$U";; esac
: > results/test.log; watch_hang results/test.log
want=0
case "$PART" in
login) want=17; run login "$U" EmailArrivalUITests;;
pet) want=18; run pet "$U" JerboaUITests;;
signup) want=23; run signup "$U" SignUpUITests;;
solo|switch)
  # InteractionTests 拍图靠脚本在旁边代拍，和 ci-uitest.sh 的 watch_shots 一样；52920594901 漏了这个，第一张就等满 120 秒。
  q=screenshots/.requests-0; mkdir -p "$q"; rm -f "$q/stop"
  ( while [ ! -f "$q/stop" ]; do for req in "$q"/*.req; do [ -e "$req" ] || continue; name=$(basename "$req" .req)
      xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1 && { rm -f "$req"; touch "$q/${name}.done"; }
    done; sleep 0.15; done ) & shooter=$!
  I=InteractionTests
  if [ "$PART" = solo ]; then want=10; run solo "$U" ContinueRecordUITests $I/testNoticeCapsule
  else want=21; run switch "$U" SwitchAccountUITests $I/testReloginKeepsUnsavedFaceLines $I/testReloginKeepsUnsavedSoloLines $I/testLoginPageAndEmail \
    $I/testLoginPageKeepsMovingAfterQuickReturn $I/testSigningOutShowsLoginPage $I/testEmailLoginReturnKeyMovesToPassword; fi
  touch "$q/stop"; wait "$shooter" || true; rm -rf "$q";;
voice) want=9  # 面对面按着不说话、来回滑、滑过去什么时候连（2026-12-31 真机），加上同一段代码里原来的四条；其余的整轮里跑
  xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许"
  E=EchoCheckUITests; run voice "$U" $E/testSilentTalksLeaveNoDots $E/testSlidingBackAndForthInSilence $E/testSlidingLinksOnlyForSpeech $E/testPressingWithEchoCancelling $E/testSpeechWaitsWithoutEchoCancelling \
    $E/testWhatWasSaidBeforeACallIsKept $E/testLateSpeechAfterACallIsDropped \
    $E/testTheFirstPressOpensTheMicrophoneAtOnce $E/testLeavingWhileConnectingGoesOnAfterwards;;
late) want=1; run late "$U" LoginPageProbeUITests;;
late2|login2)  # 代替 late、login：只有「回到登录页」换成手指真的点进去，2027-01-01 08:53 Ralph 点头
  # login2 和原来的 login 只许差两行：类名、等登录页。多差一个字就停。
  perl -pe 's/^final class EmailArrivalUITests/final class EmailArrival2UITests/; s/^        waitForLoginPage\(app, email, limit: 30\)$/        guard loginPageIsReady(app, email, limit: 30) else { return loginPage(args, mode: mode) }/' UITests/EmailArrivalUITests.swift | diff - UITests/EmailArrival2UITests.swift || { echo "login2 和原来的 login 对不上"; exit 1; }
  if [ "$PART" = late2 ]; then want=2; run late2 "$U" LoginPageProbe2UITests; else want=17; run login2 "$U" EmailArrival2UITests; fi
  echo "== 工具说点不到、改用手指点的一共 $(grep -cE "^PAGE .*工具说点不到(；|（)" results/test.log) 次" >> results/test.log;;
finger) want=1; run finger "$U" LoginFingerUITests;;  # 工具说点不到的那一刻，手指点不点得动；只查原因，不进 13 份
se|max) want=8; k="iPhone SE (3rd generation)"; [ "$PART" = max ] && k="iPhone 16 Pro Max"
  RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])")
  v=$(xcrun simctl create "pet-$PART" "$k" "$RT") || { echo "没有 $k"; exit 1; }
  xcrun simctl boot "$v"; xcrun simctl bootstatus "$v" -b >/dev/null; quiet; wake "$v"
  run "$PART" "$v" JerboaUITests/testFormStaysWholeAboveTheKeyboard JerboaUITests/testFormStaysWholeWithLargeText \
    JerboaUITests/testErrorKeepsItsDistance SignUpUITests/testEveryStepStaysWhole SignUpUITests/testEveryStepStaysWholeWithLargeText \
    SignUpUITests/testDeliveryFailureFitsWithLargeText SignUpUITests/testEveryReasonFits SignUpUITests/testEveryReasonFitsWithLargeText;;
esac
# 先打印结果，再打印现场：52886402065 里 pet、signup、max 的日志在现场那一段就断了，后面的结果一行都没有。另存一份跟着截图走。
{ grep -hE "^== |^ECHO|^PET|^PAGE|^SIGNUP|^FELT|^ARRIVE|^KEYS|^等了|秒时：|^手指真的|Test Case.*(passed|failed)|error: -|Executed" results/test.log | cut -c1-1500
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"; } > results/summary.txt
# 手指判法 Ralph 只点过 late2、login2 两份的头（2027-01-01 08:53）。别的份用到了：单独打印是哪几条，这一份先不算过。
case "$PART" in late2|login2) ;; *)
  f=$(grep -cE "^PAGE 备用 工具说点不到" results/test.log)
  if [ "$f" != 0 ]; then
    bad=1
    { echo "== 没点过头的手指判法用到了 $f 次，这一份先不算过，等 Ralph 定。用到的是："
      awk '/Test Case .* started/{t=$0; sub(/^.*-\[/,"",t); sub(/\].*$/,"",t)} /^PAGE 备用 工具说点不到/{print "== 手指：" t}' results/test.log; } >> results/summary.txt
  else echo "== 没点过头的手指判法：没用到" >> results/summary.txt; fi;;
esac
cat results/summary.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
