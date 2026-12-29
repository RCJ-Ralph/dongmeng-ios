#!/usr/bin/env bash
# 取证：打开 App 到第一帧。bare：不经过测试工具，反复关机重开模拟器再打开 App，拿系统「设置」做对照。
# test：没过的那两条测试反复跑。都是 10 秒没画出第一帧就抄现场。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p results/first screenshots; B=com.livetrans.ios
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
trace() { cat "$(xcrun simctl get_app_container "$U" $B data 2>/dev/null)/tmp/launch.txt" 2>/dev/null; }
grab() { # 进程号 名字
  local f=results/first/$2
  { date -u +%T; uptime; ps -Ao pid,pcpu,state,etime,time,ucomm -r 2>/dev/null | sed -n 1,16p; } > $f.txt
  sample $1 1 -file $f-app.txt > /dev/null 2>&1
  x=$(pgrep -x SpringBoard | head -1); [ -n "$x" ] && sample $x 1 -file $f-SpringBoard.txt > /dev/null 2>&1
  trace | grep "^$1 " >> $f.txt; echo "抄了 $2：$(sed -n 2p $f.txt)"
}
if [ "$PART" = bare ]; then
  for round in 1 2 3 4 5 6; do
    xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
    for args in "-LTScreen main-f2f-cards -LTCards 8 -LTSpeechLanguages all" "-LTScreen archive-day" "-skipLogin -LTOpening -LTCards 5" "" "-LTScreen main-f2f-cards -LTCards 8 -LTSpeechLanguages all"; do
      s0=$(python3 -c 'import time;print(time.time())')
      p=$(xcrun simctl launch --terminate-running-process "$U" $B $args 2>/dev/null | awk '{print $NF}'); n=0; g=0
      while [ $n -lt 180 ]; do trace | grep -q "^$p .*画出来了" && break; n=$((n+1)); sleep 0.5; [ $n = 20 ] && { grab $p "r$round-$p"; g=1; }; done
      echo "第 $round 轮 [${args:-什么都不带}] 等了 $(python3 -c "import time;print(round(time.time()-$s0,1))") 秒，抄了 $g；$(trace | grep "^$p " | tail -1)"
      s1=$(python3 -c 'import time;print(time.time())'); xcrun simctl launch --terminate-running-process "$U" com.apple.Preferences >/dev/null 2>&1
      echo "    对照：设置 $(python3 -c "import time;print(round(time.time()-$s1,1))") 秒；$(uptime | sed 's/.*averages*: //')"
    done
  done
else
  ( last=0; while [ ! -f results/stop ]; do sleep 1; p=$(pgrep -f "LiveTrans.app/LiveTrans" | head -1); [ -n "$p" ] || continue
    [ "$p" = "$last" ] && { n=$((n+1)); } || { last=$p; n=0; }
    if [ $n = 10 ] || [ $n = 40 ]; then trace | grep -q "^$p .*画出来了" || grab $p "t$n-$p"; fi; done ) & W=$!
  for i in 1 2 3 4 5 6; do
    [ $((i % 2)) = 1 ] && { xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null; }
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/BatchTests/testHandPictures -only-testing:LiveTransUITests/DialTests/testHoldingAfterAWeekSwipeDoesNotPickTheDay CODE_SIGNING_ALLOWED=NO > results/t$i.log 2>&1
    echo "== 第 $i 遍"; grep -hE "Test Case.*(passed|failed)|error: -|idle notification" results/t$i.log | cut -c1-260
    trace > results/launch-$i.txt
  done; touch results/stop; wait $W
fi
trace > results/launch.txt; echo "== 每次打开"; grep "画出来了\|界面出现\|App 初始化" results/launch*.txt | sort -u | cut -c1-200 | tail -150; ls results/first
exit 0
