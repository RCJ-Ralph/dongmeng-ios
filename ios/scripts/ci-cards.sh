#!/usr/bin/env bash
# 卡住时划胶囊那一行不算点：好的代码必须过；把拦它的那一行去掉再跑，必须没过，而且是停在「划一下，语言不能换」。
# 以前写坏的是核心包的 TapCheck，胶囊那一行根本不用它，所以怎么写坏都过。改的只是测试机上的这一份。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0; T=testALateSwipeOnTheCardsIsNotATap; F=App/Views/Capsules/CapsuleStage.swift
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "results/$1.log" 2>&1; }
t() { xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build "-only-testing:LiveTransUITests/CardTapUITests/$T" CODE_SIGNING_ALLOWED=NO > "results/$1.log" 2>&1; }
b build || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b build; } || { grep "error:" results/build.log | sed "s#$PWD/##" | sort -u | head -60; exit 1; }
echo "== 编译过了"
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle; quiet; watch_hang results/good.log
t good; watch_end
grep -hE "Test Case.*(passed|failed)|error: -" results/good.log | cut -c1-600
n=$(grep -cE "Test Case.*passed" results/good.log); echo "== 过了 $n 条，该有 1 条"
[ "$n" = 1 ] && grep -q "TEST EXECUTE SUCCEEDED" results/good.log || bad=1
cp "$F" results/CapsuleStage.good
perl -ni -e 'print unless /if !isCancelled, touch\?\.isTap == true \{ touchMoved\(point, at: time\) \}/' "$F"
diff results/CapsuleStage.good "$F"
if [ "$(diff results/CapsuleStage.good "$F" | grep -c '^[<>]')" != 1 ]; then echo "== 没写坏成，这一份证明不了什么"; bad=1
elif ! b build-bad; then echo "== 写坏的没编过"; grep "error:" results/build-bad.log | sort -u | head -20; bad=1
else
  t bad
  grep -hE "Test Case.*(passed|failed)|error: -" results/bad.log | cut -c1-600 | sed 's/^/写坏的：/'
  grep -qE "Test Case.*$T\]' failed" results/bad.log && grep -E "error: .*$T\]" results/bad.log | grep -q "划一下，语言不能换" && echo "== 写坏的没过，对了" || { bad=1; echo "== 写坏的没照预想没过，这条测试还是管不住"; }
fi
cp results/CapsuleStage.good "$F"
exit $bad
