#!/usr/bin/env bash
# 密码框的光标刚给它、手机就卡住 7 秒时，系统自己把光标收走（53260974278）：App 那一次不放。
# caret：原来的四条，加上「人自己收的不弹回来」「验证码和补密码两格也留得住」；正式包编译，里面不许有测试用的记录。分三次跑，中间等机器静下来，判法和等待时间都没动。
# caretoff：只拿掉这处修正，卡 7 秒再点 12 次，「刚拿到」的 3 次要照样掉。caretbad：故意收走光标，要没过，而且说得对是谁收的。每条只跑一次。
set -uo pipefail
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
U=$(cat .sim-udid); mkdir -p screenshots results; bad=0
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
errors() { grep "error:" "$1" | sed "s#$PWD/##" | sort -u | head -60; }
has() { find "$1" -path '*.app/*' -type f -exec env LC_ALL=C grep -la "caret-watch-for-tests" {} + 2>/dev/null | wc -l | tr -d ' '; }
if [ "$PART" = caret ]; then
  r() { xcodebuild build -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Release -destination 'generic/platform=iOS' -derivedDataPath release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO > results/release.log 2>&1; }
  r || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; r; } && echo "== 正式包编译过了" || { bad=1; echo "== 正式包没编过"; errors results/release.log; }
  n=$(has release/Build/Products); echo "== 正式包里有光标记录的文件：$n"; [ "$n" = 0 ] || bad=1
fi
case "$PART" in caretbad) k=steal;; caretoff) k=off;; *) k=;; esac
if [ -n "$k" ]; then scripts/ci-caret-break.sh $k || { echo "== 没换上，对照不算"; exit 1; }; fi
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { errors results/build.log; exit 1; }
echo "== 编译过了"; grep "warning:" results/build.log | grep -E "Caret|LoginField|TapGuard|Keyboard" | sed "s#$PWD/##" | sort -u | head -20
if [ "$PART" = caret ]; then n=$(has build/Build/Products); echo "== 测试包里有光标记录的文件：$n"; [ "$n" -gt 0 ] || { bad=1; echo "== 查法不灵：测试包里本来该有"; }; fi
source scripts/ci-watch.sh; settle
xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null; quiet
wake "$U"
: > results/test.log; watch_hang results/test.log
# 键盘进程换没换过：2026-12-28 录到过一次，弹键盘时 App 停了 26.5 秒，和键盘进程的连接断了，系统自己把光标收走（栈里是 queue_failedConnection）。
( old=; while [ ! -f results/watch-stop ]; do now=$(pgrep -x kbd | tr '\n' ' '); [ "$now" = "$old" ] || { echo "$(date -u +%T) 键盘进程 ${now:-没有}"; old=$now; }; sleep 1; done ) > results/kbd.txt 2>&1 &
run() { # 名字 哪几条
  local name=$1 o=() t; shift; for t in "$@"; do o+=("-only-testing:LiveTransUITests/$t"); done
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/$name.xcresult" "${o[@]}" CODE_SIGNING_ALLOWED=NO >> results/test.log 2>&1; local code=$?
  xcrun xcresulttool export attachments --path "results/$name.xcresult" --output-path "screenshots/shots-$name" > /dev/null 2>&1
  return $code
}
C=CaretUITests; want=0
case "$PART" in
caret) want=6
  run caret $C/testPasswordFieldKeepsTheCaret $C/testPasswordFieldKeepsTheCaretAfterAStall || bad=1
  # 53260974278：卡 7 秒那条一完，下一条就「has not loaded accessibility」，原因没查清。先等静下来再开下一次。
  echo "== 第一次跑完，等静下来"; quiet
  run hand $C/testTheCaretStaysWhereThePersonPutsIt $C/testTheCodeAndTheProofKeepTheCaretAfterAStall || bad=1
  echo "== 第二次跑完，等静下来"; quiet
  run who $C/testTheCaretLogSaysWho JerboaUITests/testNewPageLeavingTheAppCoversThePassword || bad=1
  n=$(grep -c "TEST EXECUTE SUCCEEDED" results/test.log); [ "$n" = 3 ] || { bad=1; echo "== 测试程序报成功 $n 次，该 3 次"; };;
caretoff) run caretoff $C/testPasswordFieldKeepsTheCaretAfterAStall && { bad=1; echo "== 拿掉修正也过了，对照不成立"; }
  l=$(grep -aE "^CARET 一共" results/test.log | tail -1)
  t=$(printf '%s' "$l" | grep -oE "卡顿[0-9]+：光标拿到后 [0-9]+ 毫秒被收走，是「外面」收的" | grep -oE "^卡顿[0-9]+" | tr '\n' ' ')
  case "$l" in "CARET 一共 12 次，掉了 3 次"*) ;; *) bad=1; echo "== 对照不成立：该正好掉 3 次";; esac
  [ "$t" = "卡顿3 卡顿7 卡顿11 " ] && echo "== 对照成立：拿掉修正，刚拿到的 3 次照样掉，都是外面收的" || { bad=1; echo "== 对照不成立：掉的是 ${t:-没有}，该是卡顿3 卡顿7 卡顿11"; }
  f=$(grep -cE "Test Case.*failed" results/test.log); [ "$f" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条，实际 $f 条"; }
  grep -E "error: -" results/test.log | grep -q "密码框的光标不能自己没了" || { bad=1; echo "== 对照不成立：没过的原因不对"; };;
caretbad) run caretbad $C/testPasswordFieldKeepsTheCaret && { bad=1; echo "== 故意收走也过了，对照不成立"; }
  l=$(grep -aE "^CARET 一共" results/test.log | tail -1)
  o=$(printf '%s' "$l" | grep -o "是「外面」收的" | wc -l | tr -d ' '); u=$(printf '%s' "$l" | grep -o "是「更新收」收的" | wc -l | tr -d ' ')
  case "$l" in "CARET 一共 30 次，掉了 10 次"*) ;; *) bad=1; echo "== 对照不成立：该正好掉 10 次";; esac
  [ "$o" = 5 ] && [ "$u" = 5 ] && echo "== 对照成立：外面收的 5 次、我们的逻辑收的 5 次都说对了" || { bad=1; echo "== 对照不成立：外面 $o 次、更新收 $u 次，各该 5 次"; }
  f=$(grep -cE "Test Case.*failed" results/test.log); [ "$f" = 1 ] || { bad=1; echo "== 对照不成立：该没过 1 条，实际 $f 条"; }
  grep -E "error: -" results/test.log | grep -q "密码框的光标不能自己没了" || { bad=1; echo "== 对照不成立：没过的原因不对"; };;
*) echo "没有这一份：$PART"; bad=1;;
esac
# 先打印结果，再打印现场。另存一份跟着截图走。
{ grep -haE "^== |^CARET|^PAGE|Test Case.*(passed|failed)|error: -|Executed|TEST EXECUTE" results/test.log | cut -c1-3000
  n=$(grep -cE "Test Case.*passed" results/test.log); echo "== 过了 $n 条，该有 $want 条"
  echo "== 栈里有「和键盘进程的连接断了」：$(grep -acE "^CARET 栈 .*failedConnection" results/test.log) 处"
  echo "== 光标：留住 $(grep -cE "^CARET .* 留住了" results/test.log) 次，掉了 $(grep -cE "^CARET .* 掉了 卡过" results/test.log) 次"
  echo "== 拦下来没放：$(grep -aoE "不放@[0-9]+@[^@]+@外面" results/test.log | sort -u | wc -l | tr -d ' ') 次（只有掉了的才印每一笔，没掉的看结果包）"; } > results/summary.txt
f=$(grep -cE "^PAGE 备用 工具说点不到" results/test.log)
[ "$f" = 0 ] || { bad=1; echo "== 没点过头的手指判法用到了 $f 次，这一份先不算过，等 Ralph 定" >> results/summary.txt; }
cat results/summary.txt; echo "== 键盘进程换过几次"; cat results/kbd.txt
[ "$(grep -cE "Test Case.*passed" results/test.log)" = "$want" ] || bad=1
watch_end
sleep 5
rm -rf results/*.xcresult
exit $bad
