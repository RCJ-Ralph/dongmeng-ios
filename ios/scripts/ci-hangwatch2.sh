#!/usr/bin/env bash
# 取证：主线程偶尔卡 30 秒，停在哪一行。只在单独的批次里跑，不进整轮。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
rm -f /tmp/lt-hang*
# 对照：模拟器外面一个什么都不做的小程序，每 0.2 秒看一次钟。它也一起停，就是整台电脑停了；它没停，就是 App 或模拟器自己的事。
perl -MTime::HiRes=time,sleep -e '$|=1; my $t=time; while (! -e "results/stop") { sleep 0.2; my $n=time; if ($n-$t>1.5) { my @g=gmtime($n); printf "电脑停了 %.1f 秒，到 %02d:%02d:%02d\n",$n-$t,@g[2,1,0] } $t=$n }' > results/beat.log 2>&1 &
( while [ ! -f results/stop ]; do echo "$(date -u +%T) $(sysctl -n vm.loadavg) $(ps -Ao pcpu,comm -r | sed -n '2,4p' | awk '{n=split($2,a,"/"); printf "%s=%s ",a[n],$1}')"; sleep 5; done ) > results/load.log 2>&1 &
# 每个记号单独在后台记，一份慢不挡下一份；同一个进程隔 6 秒再记一次，最多 4 份。
( while [ ! -f results/stop ]; do
    for m in /tmp/lt-hang-*; do [ -e "$m" ] || continue
      p=${m##*-}; n=$(ls results/hang-"$p"-*.txt 2>/dev/null | wc -l | tr -d ' '); [ "$n" -lt 4 ] || continue
      f="results/hang-$p-$n.txt"; date +%T > "$f"
      ( ps -Ao pid,pcpu,state,comm -r | head -8 | cut -c1-120 >> "$f"; sample "$p" 1 20 -mayDie >> "$f" 2>&1; echo "记完 $(date +%T)" >> "$f" ) & done
    sleep 6; done; wait ) & W=$!
xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
I=$(plutil -extract CFBundleIdentifier raw build/Build/Products/Debug-iphonesimulator/LiveTrans.app/Info.plist)
# 先故意卡 25 秒，等它记完（第一份要认符号，很慢）。
xcrun simctl launch "$U" "$I" -LTScreen main -LTHangSelf 25 > /dev/null; sleep 60
for i in $(seq 1 90); do n=$(ls results/hang-*.txt 2>/dev/null | wc -l); d=$(grep -l 记完 results/hang-*.txt 2>/dev/null | wc -l); [ "$n" -gt 0 ] && [ "$n" -eq "$d" ] && break; sleep 10; done
echo "自己试一次：$(ls results/hang-*.txt 2>/dev/null | wc -l) 份，记完 $(grep -h 记完 results/hang-*.txt | tr '\n' ' ')"; grep -h "HangWatch\|sleepForTimeInterval" results/hang-*.txt | head -3 | cut -c1-200
xcrun simctl terminate "$U" "$I"; cat /tmp/lt-hang.log; mv /tmp/lt-hang.log results/self.log; mkdir -p results/self; mv results/hang-*.txt results/self/
if [ "${PART:-hang3}" = hang3 ]; then
  echo "---- 不经过测试框架，单纯打开 80 次"
  for i in $(seq 1 80); do xcrun simctl launch "$U" "$I" > /dev/null; sleep 6
    for k in $(seq 1 60); do [ "$(grep -c 第一次回应 /tmp/lt-hang.log 2>/dev/null)" -ge "$i" ] && break; sleep 1; done
    xcrun simctl terminate "$U" "$I"; done; bad=0
else
  echo "---- 界面测试"
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/t.xcresult \
    -only-testing:LiveTransUITests/EmailArrivalUITests/testWaitingSaysSo -only-testing:LiveTransUITests/EmailArrivalUITests/testLandsOnTheMicrophone \
    -test-iterations 20 CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
  grep -hE "^ARRIVE|Test Case.*(passed|failed)|error: -" results/test.log | cut -c1-400
fi
touch results/stop; wait $W
cat /tmp/lt-hang.log; echo "== 电脑"; cat results/beat.log; echo "== 忙不忙"; cat results/load.log
for f in results/hang-*.txt; do [ -e "$f" ] || continue; echo "== $f"; sed -n 1,12p "$f"; awk '/Call graph:/{f=1} /Thread_/{t++} f&&t<=1{print} t>1{exit}' "$f" | sed -E 's/^[ +!:|]*/&/' | cut -c1-260 | head -160; done
rm -rf results/*.xcresult
exit $bad
