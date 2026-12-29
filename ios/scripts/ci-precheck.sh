#!/usr/bin/env bash
# 保底版预查：核心包单元测试，再编译 App 和界面测试。两件都做完再报，不跑界面测试。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
echo "== 编译 App 和界面测试"
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
if b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; }; then echo "编译通过"; else bad=1; echo "编译没过"; grep "error:" results/build.log | sort -u | head -40; fi
echo "== 核心包"
if swift test --package-path Packages/LiveTransCore > results/core.log 2>&1; then echo "核心包通过"; else bad=1; echo "核心包没过"; fi
grep -E "Executed|error:" results/core.log | tail -12
exit $bad
