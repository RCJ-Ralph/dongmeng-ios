#!/usr/bin/env bash
# 查 52860728584 的 extras：开屏放完换语言，面对面那次 5 秒里一个字都没打。
# 同一条测试，现在的代码跑 5 遍，换回 625ad6c 以前的写法再跑 5 遍：只有新的没过，是那一笔改坏的；两边都没过，是早就有的。
# 是为了比出原因，不是重跑到过为止：每一遍都记，现在的代码有一遍没过就算没过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
bb() { b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }; }
bb; echo "== 编译过了"
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
: > results/test.log; watch_hang results/test.log
round() {
  local i log
  for i in 1 2 3 4 5; do
    log="results/$1-$i.log"
    xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/HandUITests/testNewWordsAfterTheOpeningAreTyped CODE_SIGNING_ALLOWED=NO > "$log" 2>&1
    cat "$log" >> results/test.log
    echo "== $1 第 $i 遍 $(sysctl -n vm.loadavg)"; grep -hE "^HAND|Test Case.*(passed|failed)|error: -" "$log" | cut -c1-1200
  done
}
round new
M=App/Views/ModeSwitch/ModeStage.swift; cp "$M" results/ModeStage.good
perl -pi -e 's/guard isCovered, stillFrames == nil else \{/guard isCovered, stillFrames == 1 else {/' "$M"
cmp -s "$M" results/ModeStage.good && { echo "== 旧写法没换上"; bad=1; }
bb; round old; cp results/ModeStage.good "$M"
watch_end
for k in new old; do echo "== $k 过了 $(cat results/$k-*.log | grep -cE 'Test Case.*passed') 遍，一共 5 遍"; done
[ "$(cat results/new-*.log | grep -cE 'Test Case.*passed')" = 5 ] || bad=1
exit $bad
