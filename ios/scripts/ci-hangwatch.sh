#!/usr/bin/env bash
# 取证：登录成功进主页那一下，主线程偶尔卡 30 秒，停在哪一行。只在单独的批次里跑，不进整轮。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { grep -q "error:.*swift\|swift.*error:" results/build.log || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; } || { grep "error:" results/build.log | sort -u | head -60; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
rm -f /tmp/lt-hang*
( while [ ! -f results/stop ]; do
    for m in /tmp/lt-hang-*; do [ -e "$m" ] || continue
      p=${m##*-}; n=$(ls results/hang-"$p"-*.txt 2>/dev/null | wc -l | tr -d ' '); [ "$n" -lt 4 ] || continue
      f="results/hang-$p-$n.txt"; date +%T > "$f"; top -l 1 -o cpu -n 10 -stats pid,command,cpu,th,state | tail -11 >> "$f"; sample "$p" 2 -mayDie >> "$f" 2>&1; done
    sleep 0.5; done ) & W=$!
# 先故意卡 12 秒，看记不记得下来。
xcrun simctl install "$U" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
I=$(plutil -extract CFBundleIdentifier raw build/Build/Products/Debug-iphonesimulator/LiveTrans.app/Info.plist)
xcrun simctl launch "$U" "$I" -LTScreen main -LTHangSelf 12 > /dev/null; sleep 40
echo "自己试一次：$(ls results/hang-*.txt 2>/dev/null | wc -l) 份"; cat /tmp/lt-hang.log 2>/dev/null; xcrun simctl terminate "$U" "$I"
mkdir -p results/self; mv results/hang-*.txt results/self/ 2>/dev/null; echo "---- 下面是真的"
xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath results/t.xcresult \
  -only-testing:LiveTransUITests/EmailArrivalUITests/testWaitingSaysSo -only-testing:LiveTransUITests/EmailArrivalUITests/testLandsOnTheMicrophone \
  -only-testing:LiveTransUITests/SwitchAccountUITests/testSameAccountIsNotAsked -test-iterations 10 CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; bad=$?
touch results/stop; wait $W
grep -hE "^ARRIVE|Test Case.*(passed|failed)|error: -" results/test.log | cut -c1-400
cat /tmp/lt-hang.log
for f in results/hang-*.txt; do [ -e "$f" ] || continue; echo "== $f"; sed -n 1,12p "$f"; awk '/Call graph:/{f=1} /Thread_/{t++} f&&t<=1{print} t>1{exit}' "$f" | cut -c1-210 | head -90; done
rm -rf results/*.xcresult
exit $bad
