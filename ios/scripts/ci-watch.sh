#!/usr/bin/env bash
# 只在外面看，不碰 App、测试和等待时间。用法：source 进来，开测前 `settle`，开测时 `watch_hang <日志>`，测完 `watch_end`。
# 一、电脑自己有没有停：一个什么都不做的小程序每 0.2 秒看一次钟，隔了 1.5 秒以上就是整台电脑停了（52653572998：开关模拟器那一两分钟里停过 48 秒）。
# 二、测试框架说「没等到 App 空下来」时，马上记 App 停在哪一行（平时一次都没有，52633104538 里只有没过的那两份各一次）。
mkdir -p results
BEAT=results/beat.txt
rm -f results/watch-stop
perl -MTime::HiRes=time,sleep -e '$|=1; my $t=time; print "开始 ".int($t)."\n"; while (! -e "results/watch-stop") { sleep 0.2; my $n=time; if ($n-$t>1.5) { my @g=gmtime($n); printf "停 %d %.1f 秒，到 %02d:%02d:%02d\n",$n,$n-$t,@g[2,1,0] } $t=$n }' > "$BEAT" 2>&1 &
BEAT_PID=$!
( while [ ! -f results/watch-stop ]; do echo "$(date -u +%T) $(sysctl -n vm.loadavg) $(sysctl -n vm.swapusage | cut -c1-60)"; sleep 10; done ) > results/load.txt 2>&1 &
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

watch_hang() {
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
}

watch_end() {
  touch results/watch-stop
  wait "$BEAT_PID" "$LOAD_PID" ${HANG_PID:-} 2>/dev/null || true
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
