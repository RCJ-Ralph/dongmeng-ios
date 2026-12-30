#!/usr/bin/env bash
# 界面测试分组并行（2026-12-16 Ralph 定）：编译一次，再开 LT_UITEST_SHARDS 台模拟器（默认 2）各跑一部分。
# 测试把 before-drag / after-drag 等截图写进 screenshots/。
#
# 不用 xcodebuild 自带的 -parallel-testing：它会自己克隆模拟器，下面截图旁路截的是指定 UDID，会截错机器。
# 所以自己建模拟器、自己分组，每组一个截图旁路，请求目录按组分开（测试从环境变量 LT_SHARD 读组号）。
set -euo pipefail

SHARDS=${LT_UITEST_SHARDS:-2}
BASE=$(cat .sim-udid)
TESTS_FILE=UITests/InteractionTests.swift

# 第 0 组用截图那台；其余按同型号、同系统新建。
read -r DEVICE_TYPE RUNTIME < <(xcrun simctl list devices -j | python3 -c '
import json, sys
udid = sys.argv[1]
for runtime, items in json.load(sys.stdin)["devices"].items():
    for d in items:
        if d["udid"] == udid:
            print(d["deviceTypeIdentifier"], runtime)
' "$BASE")

UDIDS=("$BASE")
for ((i = 1; i < SHARDS; i++)); do
  UDIDS+=("$(xcrun simctl create "LT UITest $i" "$DEVICE_TYPE" "$RUNTIME")")
done
for udid in "${UDIDS[@]}"; do
  xcrun simctl boot "$udid" 2>/dev/null || true
done
for udid in "${UDIDS[@]}"; do
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl ui "$udid" appearance dark
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
done

# 不用测试框架自带的录像：它全程占着一个处理器核（VTEncoder 60%～170%，52562921925），整台机器跟着慢。改成截图，没过的照样留图。
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
grep -c 'preferredScreenCaptureFormat = "screenshots"' "$SCHEME" || { echo "录像没关掉"; exit 1; }
# 只编译一次测试包。
xcodebuild build-for-testing \
  -project LiveTrans.xcodeproj \
  -scheme LiveTrans \
  -configuration Debug \
  -destination "id=$BASE" \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO | tail -3

# 刚开机的模拟器第一次弹键盘，键盘进程要现起，忙的时候它和 App 的连接会断，系统就把输入框的焦点收走
# （2026-12-28 查「项目重命名」时录到）。真机上键盘一直在。所以测试前先弹一次，等键盘进程起来。
for udid in "${UDIDS[@]}"; do
  xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/LiveTrans.app
  xcrun simctl launch "$udid" com.livetrans.ios -LTScreen project-new >/dev/null || true
  for ((i = 0; i < 60; i++)); do pgrep -x kbd >/dev/null && break; sleep 2; done
  sleep 20
  # 系统弹窗的玻璃第一次画要现编译，外面拍一张图都要等 585 秒（52568359811）。这里先等它画完一次，别占着测试的时间。
  mkdir -p results; t0=$SECONDS; xcrun simctl io "$udid" screenshot --type=png results/warm.png >/dev/null 2>&1 || true; echo "弹窗先画一次用了 $((SECONDS - t0)) 秒"
  xcrun simctl terminate "$udid" com.livetrans.ios 2>/dev/null || true
done

# 不用 mapfile：macOS 自带 bash 3.2 没有。测试名里没有空格，直接按词拆。
TESTS=($(grep -oE 'func test[A-Za-z0-9_]+\(' "$TESTS_FILE" | sed -E 's/^func //; s/\($//'))
echo "共 ${#TESTS[@]} 个界面测试，分 $SHARDS 组"

# 按耗时分组：从最慢的开始，每个放进当前总耗时最少的那组。秒数取自 CI 49694846442（串行跑），
# 没列出的按 10 秒算。2026-12-16 按出现顺序轮流分时，最慢的几个挤在一组，两组只比串行快 1 分钟。
DURATIONS='
testEveryLanguageCodeIsFullyVisible 131
testEnglishArcFollowsEnglishAlphabet 64
testOpenDialGreekAndUkrainian 61
testFaceToFacePanelExpandsAndCollapses 60
testTappingEveryLetterSelectsTheRightLanguage 36
testAccountCenterPages 25
testHistorySearchDetailAndUndoDelete 21
testFaceToFaceRoundTrip 19
testStatusCapsuleScreens 15
'
assign() {
  for t in "${TESTS[@]}"; do
  d=$(printf '%s\n' "$DURATIONS" | awk -v n="$t" '$1 == n { print $2 }')
  echo "$t ${d:-10}"
done | sort -k2 -n -r | awk -v n="$1" '{
  best = 0
  for (i = 1; i < n; i++) if (load[i] < load[best]) best = i
  load[best] += $2
  print best, $1
} END { for (i = 0; i < n; i++) printf "第 %d 组预计 %d 秒\n", i, load[i] > "/dev/stderr" }'
}

# LT_UITEST_PART=2/3：几台机器分着跑，这台只跑第 2 份。
if [ -n "${LT_UITEST_PART:-}" ]; then
  PART=${LT_UITEST_PART%/*}
  TESTS=($(assign "${LT_UITEST_PART#*/}" | awk -v p="$((PART - 1))" '$1 == p { print $2 }'))
  echo "这台机器跑第 $LT_UITEST_PART 份，${#TESTS[@]} 个"
fi
ASSIGN=$(assign "$SHARDS")

mkdir -p screenshots results
rm -rf results/*.xcresult

watch_shots() {
  # $1 组号 $2 UDID：测试丢一个请求文件，这里在沙箱外截 1179×2556。
  local dir="screenshots/.requests-$1" udid=$2
  mkdir -p "$dir"
  rm -f "$dir/stop"
  while [ ! -f "$dir/stop" ]; do
    for req in "$dir"/*.req; do
      [ -e "$req" ] || continue
      local name
      name=$(basename "$req" .req)
      if xcrun simctl io "$udid" screenshot --type=png --mask=ignored "screenshots/$name" >/dev/null 2>&1; then
        rm -f "$req"
        touch "$dir/${name}.done"
      fi
    done
    sleep 0.15
  done
}

source scripts/ci-watch.sh; settle; watch_hang results/shard-0.log
watchers=()
runs=()
for ((s = 0; s < SHARDS; s++)); do
  only=()
  for t in $(printf '%s\n' "$ASSIGN" | awk -v s="$s" '$1 == s { print $2 }'); do
    only+=("-only-testing:LiveTransUITests/InteractionTests/$t")
  done
  watch_shots "$s" "${UDIDS[$s]}" &
  watchers+=($!)
  # TEST_RUNNER_ 前缀的变量会去掉前缀传进测试进程。
  TEST_RUNNER_LT_SHARD=$s xcodebuild test-without-building \
    -project LiveTrans.xcodeproj \
    -scheme LiveTrans \
    -configuration Debug \
    -destination "id=${UDIDS[$s]}" \
    -derivedDataPath build \
    -resultBundlePath "results/shard-$s.xcresult" \
    "${only[@]}" \
    CODE_SIGNING_ALLOWED=NO > "results/shard-$s.log" 2>&1 &
  runs+=($!)
done

status=0
for ((s = 0; s < SHARDS; s++)); do
  if wait "${runs[$s]}"; then
    echo "第 $s 组通过"
  else
    status=1
    echo "第 $s 组有失败："
    grep -E "error:|Test Case .* failed|\*\* TEST" "results/shard-$s.log" | tail -40 || true
  fi
  touch "screenshots/.requests-$s/stop"
done
for w in "${watchers[@]}"; do wait "$w" || true; done
watch_end
rm -rf screenshots/.requests-*

for ((i = 1; i < SHARDS; i++)); do
  xcrun simctl shutdown "${UDIDS[$i]}" 2>/dev/null || true
  xcrun simctl delete "${UDIDS[$i]}" 2>/dev/null || true
done
exit "$status"
