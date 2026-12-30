#!/usr/bin/env bash
# 只编译，不跑界面测试：测试要用的一份、打包用的一份（没有测试开关，常有只在这里才报的错）。把错都列出来。
set -uo pipefail
mkdir -p results; bad=0
one() { name=$1; shift
  xcodebuild "$@" > "results/$name.log" 2>&1 || { grep -q "error:.*[Ss]wift\|\.swift:.*error:" "results/$name.log" || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; xcodebuild "$@" > "results/$name.log" 2>&1; }; }
  if grep -qE "\*\* (TEST )?BUILD SUCCEEDED \*\*" "results/$name.log"; then echo "== $name 编译过了"; else bad=1; echo "== $name 没过"; grep -E "error:" "results/$name.log" | sed "s#$PWD/##" | sort -u | head -120; tail -5 "results/$name.log"; fi; }
one 测试用 build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$(cat .sim-udid)" -derivedDataPath build CODE_SIGNING_ALLOWED=NO
one 打包用 build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build-release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
echo "== 新代码的警告"; grep -hE "\.swift:[0-9]+:[0-9]+: warning:" results/测试用.log | sed "s#$PWD/##" | sort -u | grep -E "EarSpeech|EarGreeting|SpeechLine|Headphone|DetailKey|NewMark|RowOpen" | head -30
exit $bad
