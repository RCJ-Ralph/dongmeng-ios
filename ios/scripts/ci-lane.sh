#!/usr/bin/env bash
# 一台机器接着跑几份（2026-12-31）。每份原来自己占一台，都要先等到开工第 35 分钟才开测；接着跑就只等一次。
# 每份跑什么、怎么判，还是原来那几个脚本，条数一条不少。这里只管两份之间：上一份的结果收走，模拟器收拾得和刚装 App 时一样。
# 用法：ci-lane.sh <哪一份>；ci-lane.sh warm：先把 SE 和 Pro Max 建好各开一次；ci-lane.sh pack：最后收拢结果。
set -uo pipefail
P=$1; U=$(cat .sim-udid); mkdir -p lanes; APP=com.livetrans.ios
[ "$P" = pack ] && { mkdir -p results screenshots; mv lanes results/lanes; exit 0; }
[ -d build/Build/Products/Debug-iphonesimulator/LiveTrans.app ] || { echo "App 没编译出来"; exit 1; }
if [ "$P" = warm ]; then
  T=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print([r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']][-1])")
  for d in "se:iPhone SE (3rd generation)" "max:iPhone 16 Pro Max"; do
    x=$(xcrun simctl create "part-${d%%:*}" "${d#*:}" "$T") || exit 1
    xcrun simctl boot "$x" && xcrun simctl bootstatus "$x" -b > /dev/null || exit 1
    sleep 180; xcrun simctl shutdown "$x"; echo "$x" > ".sim-${d%%:*}"
  done; exit 0
fi
# 上一份要是超时被停掉，结果还没收：先收起来，剩下的进程停掉。
if [ -d results ] || [ -d screenshots ]; then [ -d results ] && touch results/watch-stop; sleep 3; mkdir -p "lanes/left-$P"; mv results screenshots "lanes/left-$P/" 2>/dev/null; fi
pkill -KILL -x xcodebuild; pkill -KILL -f "simctl io"
mkdir -p results screenshots; first=1; [ -f lanes/used ] && first=0; touch lanes/used
on=$(xcrun simctl list devices booted | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' | sort -u)
case "$P" in
se|max) [ -z "$on" ] || xcrun simctl shutdown all;;
screens-*) ;;
*)
  again=0
  if [ $first = 0 ] && { [ "$on" != "$U" ] || [ -f lanes/frozen ]; }; then xcrun simctl shutdown all; again=1; fi
  xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b > /dev/null
  if [ $first = 0 ]; then
    xcrun simctl terminate "$U" $APP; xcrun simctl uninstall "$U" $APP; xcrun simctl uninstall "$U" $APP.uitests.xctrunner
    xcrun simctl privacy "$U" reset all; xcrun simctl keychain "$U" reset
    xcrun simctl status_bar "$U" clear; xcrun simctl ui "$U" appearance light
  fi > /dev/null 2>&1
  # 重新开过机的，多等 3 分钟再说。
  [ $again = 1 ] && sleep 180;;
esac
rm -f lanes/frozen; echo "== $P 开始，$(date -u +%T)"; s=0
case "$P" in
screens-*)
  PART=$P bash scripts/ci-shots-part.sh || s=1
  if [ "$P" = screens-1 ]; then
    python3 scripts/ci-diff-screenshots.py "${GITHUB_STEP_SUMMARY:-/dev/null}" || s=1
    python3 scripts/ci-measure-elements.py screenshots/main.png DesignRefs/466-31136@3x.png || s=1
  fi;;
ui-*)
  export LT_UITEST_PART="${P#ui-}/4" LT_UITEST_SHARDS=1
  xcrun simctl launch "$U" com.apple.Preferences || true
  sleep 60
  # 每条只跑一次，不重试。只有测试程序根本没启动（一条都没开始）才再来一次。
  bash scripts/ci-uitest.sh || { ! grep -q 'Test Case' results/*.log && bash scripts/ci-uitest.sh; } || s=1
  grep -hE "Test Case.*(passed|failed)|Executed" results/*.log || true;;
se|max) PART=$P bash scripts/ci-split.sh || s=1;;
proof) bash scripts/ci-proof.sh || s=1;;
*) PART=$P bash scripts/ci-whole.sh || s=1;;
esac
for r in results/*.xcresult; do [ -d "$r" ] || continue
  xcrun xcresulttool export attachments --path "$r" --output-path "results/attachments-$(basename "$r" .xcresult)" > /dev/null 2>&1; rm -rf "$r"; done
[ -f results/frozen.txt ] && touch lanes/frozen
mkdir -p "lanes/$P"; mv results screenshots "lanes/$P/"
echo "== $P 完了，退出 ${s}，$(date -u +%T)"; exit $s
