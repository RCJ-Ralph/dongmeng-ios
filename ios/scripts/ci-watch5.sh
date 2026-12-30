#!/usr/bin/env bash
# 第 11 轮没过的四条：照原样各跑 5 遍，再在把处理器占满的情况下各跑 2 遍。
# 同时记主线程停了多久、每一下触摸发生和送到的时间、焦点被谁拿走、键盘进程有没有退出。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
mkdir -p screenshots/.requests-0
# 测试要截图时丢一个请求文件，这里在沙箱外拍。没有它，测试会在截图那步等满 120 秒算没过。
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
sysctl -n hw.ncpu machdep.cpu.brand_string
[ "$PART" = one ] && T="testSoloMicrophoneAndRecording testMenuHoldRenamesAndDeletes" || T="testProjectEditorSwapsLanguagesAndFocusesName testLongSentenceRestsAtItsEnd"
keys() { ps -axo pid,etime,comm | grep -iE "InputUI|KeyboardUI|kbd|TextInput" | grep -v grep | sed 's/ \/.*\// /' | tr -s ' ' | tr '\n' ';'; }
one() {
  local n=$1-$2
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag" OR process == "ReportCrash" OR (process == "launchd_sim" AND eventMessage CONTAINS[c] "exited") OR (process == "SpringBoard" AND eventMessage CONTAINS[c] "exited")' > results/watch-$n.log 2>&1 & local l=$!
  sleep 2
  echo "== $n 开始 $(date -u +%T) $(uptime | sed 's/.*load/load/') 键盘 $(keys)"
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/$n.xcresult -only-testing:LiveTransUITests/InteractionTests/$1 CODE_SIGNING_ALLOWED=NO > results/ui-$n.log 2>&1
  sleep 2; kill $l 2>/dev/null
  echo "   结束 $(date -u +%T) $(uptime | sed 's/.*load/load/') 键盘 $(keys)"
  grep -E "Test Case.*(passed|failed)|error: -" results/ui-$n.log | cut -c1-260
  echo "   停过：$(grep -o '主线程停了.*' results/watch-$n.log | sort -t' ' -k2 -rn | head -4 | tr '\n' ' ') 触摸最晚：$(grep -o '晚到 [0-9.]*' results/watch-$n.log | sort -k2 -rn | head -3 | tr '\n' ' ')"
  if grep -q "^Test Case.*passed" results/ui-$n.log; then rm -rf results/$n.xcresult; else
    grep -vE " 栈 |线程 [0-9]|取主|触摸 移动" results/watch-$n.log | sed 's/^[0-9-]* \([0-9:.]*\).*ASK/\1 ASK/' | cut -c1-230 | tail -90
    mkdir -p results/att-$n; xcrun xcresulttool export attachments --path results/$n.xcresult --output-path results/att-$n >/dev/null 2>&1; rm -rf results/$n.xcresult; fi
}
for i in 1 2 3 4 5; do for t in $T; do one $t $i; done; done
echo "== 占满处理器"
for k in $(seq $(( $(sysctl -n hw.ncpu) * 2 ))); do yes > /dev/null & done
for i in 6 7; do for t in $T; do one $t $i; done; done
killall yes
touch results/stop; wait $SHOTS
exit 0
