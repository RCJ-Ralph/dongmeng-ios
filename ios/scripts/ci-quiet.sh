#!/usr/bin/env bash
# 对照：cold 每遍重新开机马上跑（照第 1 遍没过的样子）；quiet 等机器闲下来、关掉测试自带的录屏再跑。
# App 自己记商标键什么时候开始动、什么时候停稳。
# 反复跑这一条；关了 4 秒还没关掉就当场抓：进程还在不在、什么状态、每个线程停在哪、系统日志怎么说。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
if [ "$PART" = quiet ]; then
  python3 - <<'PY'
import re,glob
for p in glob.glob('LiveTrans.xcodeproj/xcshareddata/xcschemes/*.xcscheme'):
    s=open(p).read(); a=s.index('<TestAction'); b=s.index('>',a); h=s[a:b]
    h=re.sub(r'\s+(preferredScreenCaptureFormat|systemAttachmentLifetime)\s*=\s*"[^"]*"','',h)
    h+=' preferredScreenCaptureFormat = "screenshots" systemAttachmentLifetime = "keepNever"'
    open(p,'w').write(s[:a]+h+s[b:]); print(p,h)
PY
fi
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -30; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
mkdir -p screenshots/.requests-0
( while [ ! -f results/stop ]; do for q in screenshots/.requests-0/*.req; do [ -e "$q" ] || continue; n=$(basename "$q" .req)
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1 && rm -f "$q" && touch "screenshots/.requests-0/$n.done"; done; sleep 0.2; done ) & SHOTS=$!
# $1 日志 $2 名字
catch() {
  local seen=0 since=0 last="" l pid
  while [ ! -f results/$2.over ]; do
    l=$(grep -E "^ +t = " "$1" 2>/dev/null | tail -1)
    if [ "$l" != "$last" ]; then last=$l; since=$SECONDS; seen=0; fi
    case "$l" in *"Terminate com.livetrans.ios:"*)
      pid=${l##*:}
      if [ $seen -lt 3 ] && [ $((SECONDS - since)) -ge $((4 + seen * 12)) ]; then
        seen=$((seen + 1))
        { echo "#### $2 第 $seen 次抓，关了 $((SECONDS - since)) 秒，$(date -u +%T)，$(uptime | sed 's/.*load/load/')"; echo "$l"
          ps -o pid,ppid,state,%cpu,etime,command -p "$pid" | cut -c1-160 || echo "进程已经不在"
          ps -axo %cpu,state,comm -r | head -8 | cut -c1-120; } >> results/$2-term.txt 2>&1
        ( sample "$pid" 2 -file results/$2-sample-$seen.txt >/dev/null 2>&1 & s=$!; ( sleep 25; kill -9 $s 2>/dev/null ) & wait $s 2>/dev/null )
      fi;; esac
    sleep 1
  done
}
rest() { # 等前一分钟的负载降到 12 以下，最多 8 分钟
  for ((i = 0; i < 48; i++)); do [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt 12 ] && break; sleep 10; done; }
[ "$PART" = cold ] && N=6 || N=8
if [ "$PART" = quiet ]; then xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app; xcrun simctl launch "$U" com.livetrans.ios -LTScreen f2f-lines-7-rec >/dev/null; sleep 60; xcrun simctl terminate "$U" com.livetrans.ios; fi
for k in $(seq $N); do
  n=run-$k
  if [ "$PART" = cold ]; then xcrun simctl shutdown "$U"; sleep 5; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null; else rest; fi
  echo "== $n 开始 $(date -u +%T) $(uptime | sed 's/.*load/load/')"
  from=$(date '+%Y-%m-%d %H:%M:%S')
  : > results/$n.log; catch results/$n.log $n & C=$!
  ( for i in 1 2 3 4 5 6 7 8; do sleep 20; echo "$(date -u +%T) $(uptime | sed 's/.*averages: //') 录屏进程 $(pgrep -f VTEncoderXPC | wc -l | tr -d ' ')"; done > results/$n-load.txt ) & W=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/$n.xcresult -only-testing:LiveTransUITests/InteractionTests/testRecordingTimeMovesIntoKeys CODE_SIGNING_ALLOWED=NO > results/$n.log 2>&1
  touch results/$n.over; wait $C; kill $W 2>/dev/null
  grep -E "Test Case.*(passed|failed)|error: -" results/$n.log | cut -c1-900
  awk '/^ +t = /{v=$3+0; if(p) printf "   关 App 用了 %.1f 秒\n", v-q; p=($0 ~ /Terminate com/); q=v}' results/$n.log
  awk '/^ +t = /{v=$3+0; if(p){n++; s+=v-q; if(v-q>m)m=v-q}; p=($0 ~ /Find the "f2f.more" Button$/); q=v} END{if(n) printf "   查一次商标键平均 %.1f 秒\n", s/n}' results/$n.log
  tail -3 results/$n-load.txt
  xcrun simctl spawn "$U" log show --start "$from" --style compact --predicate 'process == "LiveTrans" AND eventMessage CONTAINS "ASK "' 2>/dev/null | grep ASK | sed 's/^[0-9-]* \([0-9:.]*\).*ASK/   \1/'
  grep -q "^Test Case.*passed" results/$n.log || { mkdir -p results/att-$n; xcrun xcresulttool export attachments --path results/$n.xcresult --output-path results/att-$n >/dev/null 2>&1; }
  rm -rf results/$n.xcresult
  [ -f results/$n-term.txt ] && { cat results/$n-term.txt
    xcrun simctl spawn "$U" log show --start "$from" --style compact --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "com.livetrans.ios" AND (eventMessage CONTAINS "exit context" OR eventMessage CONTAINS "Process exited" OR eventMessage CONTAINS "pending exit")' 2>/dev/null | cut -c1-200 | tail -15; }
done
touch results/stop; wait $SHOTS
exit 0
