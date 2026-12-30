#!/usr/bin/env bash
# 取证：点了一下、划了一下 App 没反应，是触摸没送到，还是 App 收到了没理。只在单独的批次里跑，不进整轮。测试原样，一个字没改。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
rm -f /tmp/lt-hang* /tmp/lt-touch.log
perl -MTime::HiRes=time,sleep -e '$|=1; my $t=time; while (! -e "results/stop") { sleep 0.2; my $n=time; if ($n-$t>1.5) { my @g=gmtime($n); printf "电脑停了 %.1f 秒，到 %02d:%02d:%02d\n",$n-$t,@g[2,1,0] } $t=$n }' > results/beat.log 2>&1 &
( while [ ! -f results/stop ]; do echo "$(date -u +%T) $(sysctl -n vm.loadavg) $(ps -Ao pcpu,comm -r | sed -n '2,4p' | awk '{n=split($2,a,"/"); printf "%s=%s ",a[n],$1}')"; sleep 5; done ) > results/load.log 2>&1 &
# 主线程 8 秒没回应就记停在哪一行。
( while [ ! -f results/stop ]; do
    for m in /tmp/lt-hang-*; do [ -e "$m" ] || continue
      p=${m##*-}; n=$(ls results/hang-"$p"-*.txt 2>/dev/null | wc -l | tr -d ' '); [ "$n" -lt 3 ] || continue
      f="results/hang-$p-$n.txt"; date +%T > "$f"; ( sample "$p" 1 20 -mayDie >> "$f" 2>&1; echo "记完 $(date +%T)" >> "$f" ) & done
    sleep 6; done; wait ) & W=$!
O=(); bad=0
case "$PART" in
  tap) rounds=1; O=(-only-testing:LiveTransUITests/MenuBackTests/testRecordsGoBackToMenu -only-testing:LiveTransUITests/MenuBackTests/testSearchResultGoesBackToSearch -test-iterations 20) ;;
  swipe) rounds=8; O=(-only-testing:LiveTransUITests/BatchTests/testArchivePictures -test-iterations 2) ;;
esac
end=$(( $(date +%s) + 3900 ))
for r in $(seq 1 $rounds); do
  [ "$(date +%s)" -lt "$end" ] || break
  xcrun simctl shutdown "$U"; sleep 5; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
  echo "---- 第 $r 轮，$(date -u +%T) 开好机"; echo "0 $(date +%s) 第 $r 轮" >> /tmp/lt-touch.log
  # 和没过的那一份一样录着像。
  xcrun simctl io "$U" recordVideo --codec=h264 --force "screenshots/$PART-$r.mp4" > /dev/null 2>&1 & v=$!
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$r.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > "results/test$r.log" 2>&1 || bad=1
  kill -INT $v; wait $v
  grep -hE "Test Case.*(passed|failed)|error: -|Executed" "results/test$r.log" | cut -c1-300
done
touch results/stop; wait $W
cp /tmp/lt-touch.log results/touch.log; cp /tmp/lt-hang.log results/hang.log 2>/dev/null
echo "== 触摸"; cut -c1-160 results/touch.log | tail -900; echo "== 没回应"; grep 没回应 results/hang.log; echo "== 电脑"; cat results/beat.log
for f in results/hang-*.txt; do [ -e "$f" ] || continue; echo "== $f"; awk '/Call graph:/{f=1} /Thread_/{t++} f&&t<=1{print} t>1{exit}' "$f" | cut -c1-260 | head -120; done
rm -rf results/*.xcresult
exit $bad
