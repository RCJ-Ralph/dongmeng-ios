#!/usr/bin/env bash
# 只在外面看，不碰 App、测试和等待时间。用法：source 进来，开测前 `settle`，开测时 `watch_hang <日志>`，测完 `watch_end`。
# 一、电脑自己有没有停：一个什么都不做的小程序每 0.2 秒看一次钟，隔了 1.5 秒以上就是整台电脑停了（52653572998：开关模拟器那一两分钟里停过 48 秒）。
# 二、测试框架说「没等到 App 空下来」时，马上记 App 停在哪一行（平时一次都没有，52633104538 里只有没过的那两份各一次）。
# 三、模拟器整个停住就停掉测试；一条都还没开始的，把模拟器重启再跑一次，只许一次，结果里写明「重来过」（见下面的 xcodebuild）。
mkdir -p results
BEAT=results/beat.txt
rm -f results/watch-stop
perl -MTime::HiRes=time,sleep -e '$|=1; my $t=time; print "开始 ".int($t)."\n"; while (! -e "results/watch-stop") { sleep 0.2; my $n=time; if ($n-$t>1.5) { my @g=gmtime($n); printf "停 %d %.1f 秒，到 %02d:%02d:%02d\n",$n,$n-$t,@g[2,1,0] } $t=$n }' > "$BEAT" 2>&1 &
BEAT_PID=$!
( while [ ! -f results/watch-stop ]; do echo "$(date -u +%T) $(sysctl -n vm.loadavg) $(sysctl -n vm.swapusage | cut -c1-60) 显卡重启 $(pgrep -x DumpGPURestart | wc -l | tr -d ' ')"; sleep 10; done ) > results/load.txt 2>&1 &
LOAD_PID=$!

# 等到连着 60 秒没停过再开测，最多等 10 分钟。
# 每次 App 打开后一两分钟不理人，都落在租来的电脑开工后第 19 到 32 分钟（52633104538 的界面 2/4 和 new，52660620668 的 swipe 第 1 轮），
# 过了这一段，同一份 App 同一条测试再没有过。所以先等到第 35 分钟。只是晚一点开始，测试里的等待时间和判断一个没动。
settle() {
  local t0=$SECONDS last born
  born=$(stat -f %B "${GITHUB_WORKSPACE:-..}/.git" 2>/dev/null || date +%s)
  while [ $(($(date +%s) - born)) -lt 2100 ]; do sleep 10; done
  echo "开工后第 $((($(date +%s) - born) / 60)) 分钟"
  t0=$SECONDS
  while [ $((SECONDS - t0)) -lt 600 ]; do
    last=$(awk '/^(开始|停) /{t=$2} END{print t+0}' "$BEAT")
    # 还没记下「开始」时是 0，不能当成稳了。
    [ "$last" -gt 0 ] && [ $(($(date +%s) - last)) -ge 60 ] && break
    sleep 3
  done
  echo "等电脑稳下来用了 $((SECONDS - t0)) 秒，$(sysctl -n vm.loadavg)"
}

# 模拟器刚开起来那几分钟，后台一堆活挤在一起。52886402065 里开完马上就测的几份，开测时 1 分钟负载 247 到 408，
# login 17 条一条都没连上，pet、signup 的头一两条 60 秒没连上；同一轮 extras 开完等稳了才测，开测时 61，12 条全过。
# 所以开完模拟器再等到负载连着 30 秒低于 80。只是晚一点开始，测试里的等待时间和判断一个没动。
# 最多等 25 分钟：52968126800 的 voice 等满 10 分钟时负载还有 262，照样开测，App 的进程一直没起来；那台 13:48 才低于 80，要等 16 分钟。
quiet() {
  local t0=$SECONDS calm=0 now
  while [ $((SECONDS - t0)) -lt 1500 ]; do
    now=$(sysctl -n vm.loadavg | awk '{print int($2)}')
    if [ "${now:-999}" -lt 80 ]; then calm=$((calm + 1)); else calm=0; fi
    [ $calm -ge 6 ] && break
    sleep 5
  done
  echo "开完模拟器又等了 $((SECONDS - t0)) 秒，$(sysctl -n vm.loadavg)"
}

# 叫醒键盘：新开的模拟器头一回真的打字，系统键盘要先启动，53243783872 的 signup 第一条打完 20.7 秒字才到，那条只等 20 秒。
# 开测前先在系统「设置」的搜索框里打几个字。不打开我们的 App，日志单独放，不算条数，也不算过不过；叫不醒也照样往下测。
# 里面等字最多 60 秒；连打开测试程序一起最多 5 分钟，到了就停掉它往下走。用法：`quiet` 之后、`watch_hang` 之前 `wake <模拟器>`。
wake() {
  local u=$1 p i t0=$SECONDS line
  command xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$u" -derivedDataPath build -only-testing:LiveTransUITests/KeyboardWake CODE_SIGNING_ALLOWED=NO > results/wake.log 2>&1 &
  p=$!
  for ((i = 0; i < ${LT_WAKE:-300}; i++)); do kill -0 "$p" 2>/dev/null || break; sleep 1; done
  if kill -0 "$p" 2>/dev/null; then
    kill -INT "$p" 2>/dev/null || true
    for ((i = 0; i < 20; i++)); do kill -0 "$p" 2>/dev/null || break; sleep 1; done
    kill -9 "$p" 2>/dev/null || true
    echo "WAKE 没叫醒：$((SECONDS - t0)) 秒还没做完，停掉了" >> results/wake.log
  fi
  wait "$p" 2>/dev/null || true
  line=$(grep -a "^WAKE " results/wake.log | tail -1 || true)
  echo "叫醒键盘，不算过不过：${line:-WAKE 没叫醒：没跑成}；前后一共 $((SECONDS - t0)) 秒" | tee results/wake.txt
  # 打开「设置」也要忙一阵，和刚开完模拟器一样等它静下来。
  quiet
}

watch_hang() {
  LT_LOG=$1
  ( n=0; seen=0
    while [ ! -f results/watch-stop ] && [ $n -lt 4 ]; do
      now=$(cat "$1" 2>/dev/null | grep -cE "idle notification not received|Unable to monitor event loop|Timed out while synthesizing|main thread busy" || true)
      if [ "${now:-0}" -gt "$seen" ]; then
        seen=$now; f="results/stuck-$n.txt"; n=$((n + 1)); p=$(pgrep -x LiveTrans | tail -1 || true)
        { date -u +%T; sysctl -n vm.loadavg vm.swapusage; vm_stat | head -8; ps -Ao pid,pcpu,pmem,state,comm -r | head -15 | cut -c1-120; } > "$f" 2>&1
        # sample 记 1 秒时一条都没记到（52660620668，15 次都是空的）：记久一点，再用 spindump 看它是不是卡在系统里读磁盘。
        [ -n "$p" ] && {
          { ps -M "$p" | head -12 | cut -c1-120; iostat -c 3 -w 1; } >> "$f" 2>&1 || true
          sudo -n spindump "$p" 5 50 -onlyTarget -o "results/spin-$((n - 1)).txt" > /dev/null 2>&1 || echo "spindump 没记成" >> "$f"
          sudo -n chmod a+rw "results/spin-$((n - 1)).txt" 2>/dev/null || true
          sample "$p" 10 20 -mayDie >> "$f" 2>&1 || true
        }
      fi
      sleep 0.5
    done ) &
  HANG_PID=$!
  watch_frozen "$1" ""
}

# 第二个参数：重来的那一次写 -2，两次的现场各存各的。
watch_frozen() {
  # 三、模拟器整个停住（52713243079 的界面 3/4：外面的截图命令 50 分钟没返回，一直等到两小时上限，后面的证据全没了）。
  # 日志 LT_FROZEN 秒没多一个字就记下现场、停掉测试。已经有测试开始的照样算没过，不重跑。单条测试最长的也远不到这么久。
  ( set +e; last=-1; since=$SECONDS
    while [ ! -f results/watch-stop ]; do
      sleep 5; size=$(cat "$1" 2>/dev/null | wc -c | tr -d ' ' || true)
      [ "$size" != "$last" ] && { last=$size; since=$SECONDS; continue; }
      [ $((SECONDS - since)) -ge "${LT_FROZEN:-900}" ] || continue
      { date -u +%T; echo "日志 $((SECONDS - since)) 秒没动静"; tail -5 "$1"; sysctl -n vm.loadavg; ps -Ao pid,etime,pcpu,state,command | grep -E "simctl|xcodebuild|LiveTrans|SpringBoard|backboardd|SimRender|SimMetal" | grep -v grep | cut -c1-160; } > "results/frozen$2.txt" 2>&1
      # App 的进程起没起来、模拟器自己记了什么。只放进加密的结果包，不打印。
      { pgrep -x LiveTrans > /dev/null && echo "App 的进程在" || echo "没有 App 的进程"
        pgrep -f LiveTransUITests-Runner.app > /dev/null && echo "测试程序的进程在" || echo "没有测试程序的进程"
        echo "== 模拟器里有哪些"; ps -Ao etime,pcpu,comm | grep -E "CoreSimulator/(Volumes|Devices)" | sed -E 's#^ *([^ ]+) +([^ ]+) .*/#\1 \2 #' || true; echo "== 最忙的"; ps -Ao pid,ppid,etime,pcpu,state,comm -r | head -40 | cut -c1-160
        for l in "$HOME/Library/Logs/CoreSimulator/CoreSimulator.log" "$HOME"/Library/Logs/CoreSimulator/*/system.log; do [ -f "$l" ] && { echo "== ${l#$HOME/}"; tail -400 "$l" | cut -c1-400; }; done; } > "results/frozen-sim$2.txt" 2>&1
      for n in SpringBoard backboardd LiveTrans SimRenderServer; do p=$(pgrep -x "$n" | tail -1 || true); [ -n "$p" ] || continue
        sample "$p" 3 20 -mayDie -file "results/frozen-$n$2.sample" > /dev/null 2>&1 & k=$!; for _ in $(seq 1 60); do kill -0 $k 2>/dev/null || break; sleep 1; done; kill -9 $k 2>/dev/null || true; done
      pkill -INT -x xcodebuild || true
      for _ in $(seq 1 24); do pgrep -x xcodebuild > /dev/null || break; sleep 5; done
      pkill -KILL -x xcodebuild || true; pkill -KILL -f "simctl io" || true
      break
    done ) &
  FROZEN_PID=$!
}

# 最多等这么多秒，过了就不等了。
within() {
  local s=$1 p i; shift
  "$@" & p=$!
  for ((i = 0; i < s; i++)); do kill -0 "$p" 2>/dev/null || break; sleep 1; done
  if kill -0 "$p" 2>/dev/null; then kill -9 "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; return 124; fi
  wait "$p"
}

# 代替测试脚本里的 xcodebuild：别的用法原样交过去。只有四样都对才重来一次：在跑测试、是下面两种原因之一、一条测试都还没开始、这台还没重来过。
# 一、看守因为停住停掉的。二、测试机没准备好：测试程序起来了，系统没把界面测试准备好就退出（53243783872 的 late2、53200629887 的 midline），
# 日志里是「The test runner failed to initialize for UI testing」。第二种 2027-01-02 加的；重来以前 App 的进程在不在，写进 again.txt。
# 53185779420 的 pressbad、53197497918 的 eightbad、2027-01-01 的 busy 三份都是这样：xcodebuild 起来了，测试程序 15 分钟没在模拟器里打开，
# 这时 App 和测试一行都没跑，重来不会盖住它们的毛病。好的几份从这里到第一条开始是 45 到 90 秒。
UNREADY="failed to initialize for UI testing"
xcodebuild() {
  local code=0 u="" bundle="" last="" a t why=""
  command xcodebuild "$@" || code=$?
  case " $* " in *" test-without-building "*) ;; *) return $code;; esac
  if [ $code = 0 ] || [ -f results/watch-stop ] || [ -f results/again.txt ]; then return $code; fi
  if [ -f results/frozen.txt ]; then why="模拟器停住"
  elif grep -qa "$UNREADY" "$LT_LOG"; then why="测试机没准备好界面测试（$UNREADY）"
  else return $code; fi
  if grep -qaE "Test (Case|Suite) .*started" "$LT_LOG"; then
    if [ -f results/frozen.txt ]; then wait "$FROZEN_PID" 2>/dev/null || true; fi
    echo "== 没有重来：$why，以前已经有测试开始了，照旧算没过"; return $code
  fi
  # 停住的那种：看守还在收尾，它最后会再停一次 xcodebuild，等它做完。没准备好的那种：看守还在看，先停掉，不然重启那段没有新日志，会被当成停住。
  [ -f results/frozen.txt ] || kill "$FROZEN_PID" 2>/dev/null || true
  wait "$FROZEN_PID" 2>/dev/null || true
  for a in "$@"; do
    case "$last" in -destination) u=${a#*id=}; u=${u%%,*};; -resultBundlePath) bundle=$a;; esac
    last=$a
  done
  t=$SECONDS
  echo "== 重来过：$why，一条测试都还没开始，重启模拟器再跑一次（只这一次）" | tee results/again.txt
  { date -u +%T; sysctl -n vm.loadavg; pgrep -x LiveTrans > /dev/null && echo "重来以前 App 的进程在" || echo "重来以前没有 App 的进程"; } >> results/again.txt
  within 180 xcrun simctl shutdown "$u" || echo "关模拟器没成：$?" >> results/again.txt
  within 900 xcrun simctl bootstatus "$u" -b > /dev/null || { echo "== 模拟器没能重启，没有再跑，算没过" | tee -a results/again.txt; return $code; }
  quiet >> results/again.txt
  # 重启以后键盘又是没起来的。开跑前叫醒过的那几份，再叫醒一次。
  if [ -f results/wake.txt ]; then wake "$u" >> results/again.txt; fi
  if [ -n "$bundle" ] && [ -e "$bundle" ]; then mv "$bundle" "${bundle%.xcresult}-first.xcresult"; fi
  echo "重启和等稳一共 $((SECONDS - t)) 秒" >> results/again.txt
  watch_frozen "$LT_LOG" -2
  # 第一次的字留一份，第二次说没说「没准备好」只看后来多出来的。
  a=$(wc -c < "$LT_LOG" | tr -d ' ')
  code=0; command xcodebuild "$@" || code=$?
  if [ -f results/frozen-2.txt ]; then echo "== 第二次又停住了，不再重来，算没过" | tee -a results/again.txt
  elif [ $code != 0 ] && tail -c +$((a + 1)) "$LT_LOG" | grep -qa "$UNREADY"; then echo "== 第二次还是没准备好，不再重来，算没过" | tee -a results/again.txt; fi
  return $code
}

watch_end() {
  touch results/watch-stop
  wait "$BEAT_PID" "$LOAD_PID" ${HANG_PID:-} ${FROZEN_PID:-} 2>/dev/null || true
  if [ -f results/again.txt ]; then cat results/again.txt; fi
  for f in results/frozen.txt results/frozen-2.txt; do [ -f "$f" ] || continue; echo "== 模拟器停住了，测试是看守停掉的（${f#results/}）"; cat "$f"; done
  echo "== 电脑停过"; grep '^停' "$BEAT" | cut -d' ' -f3- || true
  for f in results/stuck-*.txt; do [ -e "$f" ] || continue
    echo "== $f"; sed -n 1,45p "$f"
    awk '/Call graph:/{f=1} /Thread_/{t++} f&&t<=1&&/^ +[+0-9]/{print} t>1{exit}' "$f" | cut -c1-240 | head -120
  done
  for f in results/spin-*.txt; do [ -e "$f" ] || continue
    echo "== $f"; grep -nE "^Process:|^Note:|Num samples|CPU Time|Suspended|suspended" "$f" | head -20
    awk '/^ *Thread 0x/{t++} t==1{print} t>1{exit}' "$f" | cut -c1-220 | head -120
  done
}
