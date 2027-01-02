#!/usr/bin/env bash
# 对照重测（对照的意思：故意拿掉修正，测试要能抓到）。cutten：接着试 10 秒拿掉；cutcall：断着时接着说、来电话两处拿掉。
# 先单独跑 testRecordingGoesOnWhileOffline，对照看这一次；再按原来的次序连着跑，只为看第二次打开 App 时停在哪（三次都没起来），不算进对照。测试和判断一个没改。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; E=EchoCheckUITests
case "$PART" in cutten) scripts/ci-cut-ten.sh ten;; cutcall) scripts/ci-cut-call.sh;; *) false;; esac || { echo "== 没拿掉，对照不算"; exit 1; }
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 编译过了"
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许"
run() { # 名字 哪几条
  local name=$1 o=() t; shift; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1; local code=$?
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
  return $code
}
# 只在外面看：日志停在「Wait for accessibility to load」超过 10 秒，就记 App 的进程在不在、停在哪一行。
( seen=0; while [ ! -f results/watch-stop ]; do sleep 1
    n=$(grep -ac "Wait for accessibility to load" results/test.log 2>/dev/null || true); [ "${n:-0}" -gt "$seen" ] || continue
    sleep 10; seen=$n; tail -1 results/test.log | grep -qa "Wait for accessibility to load" || continue
    for k in 1 2; do f=results/open-$n-$k.txt; p=$(pgrep -x LiveTrans | tail -1 || true)
      { date -u +%T; sysctl -n vm.loadavg; echo "App 的进程：${p:-没有}"; ps -Ao pid,ppid,etime,pcpu,state,comm -r | head -30 | cut -c1-150; } > "$f" 2>&1
      [ -n "$p" ] && sample "$p" 3 20 -mayDie -file "results/open-$n-$k.sample" > /dev/null 2>&1
      for m in mediaserverd coreaudiod SpringBoard; do q=$(pgrep -x $m | tail -1 || true); [ -n "$q" ] && sample "$q" 2 20 -mayDie -file "results/open-$n-$k-$m.sample" > /dev/null 2>&1; done
      sleep 12; done
  done ) &
: > results/test.log; watch_hang results/test.log
run alone $E/testRecordingGoesOnWhileOffline && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
cp results/test.log results/alone.log
why() { grep -E "error: -.*testRecordingGoesOnWhileOffline\]" results/alone.log | grep -qE "$1" && echo "== 对照成立：$2" || { bad=1; echo "== 对照不成立：$2"; }; }
if [ "$PART" = cutten ]; then
  why "刚接上又断：先不提示 错" "不改的话，单向刚接上又断马上失败"
  same=("没录音：20 秒后停下" "没配好：马上提示" "录着音：没停" "录着音：还没停" "停录音 20 秒后停下")
else
  why "断着时来电话：挂断以后接着试 错" "不改的话，挂断以后马上说失败"
  why "打着电话又断：这一段还在 错" "不改的话，在电话里就说失败"
  same=("没录音：20 秒后停下" "刚接上又断：10 秒到点就停" "又断一次还是同一个 10 秒" "没配好：马上提示" "录着音：还没停" "停录音 20 秒后停下")
fi
for n in "${same[@]}"; do grep -qaE "^ECHO 断网 .*$n 对" results/alone.log || { bad=1; echo "== 对照里别的也变了：$n"; }; done
[ "$(grep -caE "Test Case.*failed" results/alone.log)" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条"; }
grep -aE "error: -" results/alone.log | cut -c1-600
if [ ! -f results/frozen.txt ]; then
  quiet; run after $E/testChangingNetworksKeepsTheSentence $E/testRecordingGoesOnWhileOffline || true
  grep -qa "has not loaded accessibility" results/test.log && echo "== 连着跑：第二次打开没起来，现场在结果包里" || echo "== 连着跑：这次起来了"
fi
watch_end
( cd results; cat open-*.txt 2>/dev/null | grep -E "^App 的进程" ) || true
grep -aE "Test Case.*(passed|failed)" results/test.log | tee results/summary.txt
sleep 5; rm -rf results/*.xcresult
exit $bad
