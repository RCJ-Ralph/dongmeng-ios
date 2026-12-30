#!/usr/bin/env bash
# 整轮里除 InteractionTests 以外的全部界面测试，分六份。每条只跑一次，不重试。
set -uo pipefail
# 不用测试框架自带的录像：它全程占着一个处理器核（VTEncoder 60%～170%，52562921925），整台机器跟着慢。改成截图，没过的照样留图。
SCHEME=LiveTrans.xcodeproj/xcshareddata/xcschemes/LiveTrans.xcscheme
grep -q preferredScreenCaptureFormat "$SCHEME" || perl -pi -e 's/<TestAction\b/<TestAction preferredScreenCaptureFormat = "screenshots"/' "$SCHEME"
grep -c 'preferredScreenCaptureFormat = "screenshots"' "$SCHEME" || { echo "录像没关掉"; exit 1; }
U=$(cat .sim-udid); mkdir -p screenshots results
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head -40; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
source scripts/ci-watch.sh; settle
# 测试里的截图由外面拍（和 ci-uitest.sh 一样）
Q=screenshots/.requests-0; mkdir -p $Q
( while [ ! -f $Q/stop ]; do for q in $Q/*.req; do [ -f "$q" ] || continue; n=$(basename "$q" .req); rm -f "$q"
  xcrun simctl io "$U" screenshot --type=png --mask=ignored "screenshots/$n" >/dev/null 2>&1; touch "$Q/$n.done"; done; sleep 0.1; done ) &
snap=$!
O=(); case "$PART" in
new) T=(BatchTests MenuBackTests);;
more) T=(DialTests RingTests SwitchAccountUITests);;
touch) T=(CardTapUITests DuoUITests KeyTapUITests);;
edge) T=(EdgeDoorUITests HandUITests MenuPushTests);;
voice) T=(EchoCheckUITests SoloVoiceUITests); xcrun simctl privacy "$U" grant microphone com.livetrans.ios || echo "话筒权限没先给上，测试里会点允许";;
mid) T=(MidlineUITests EmailArrivalUITests);;
talk) T=(ContinueRecordUITests HeadphoneUITests);;
row) T=(RowOpenUITests KeyboardUITests);;
*) echo "不认得 $PART"; exit 2;;
esac
for t in "${T[@]}"; do O+=("-only-testing:LiveTransUITests/$t"); done
watch_hang results/test.log
for i in 1 2 3; do
  [ "$PART" = new ] && { xcrun simctl io "$U" recordVideo --codec=h264 --force screenshots/batch.mp4 > /dev/null 2>&1 & r=$!; }
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -resultBundlePath "results/t$i.xcresult" "${O[@]}" CODE_SIGNING_ALLOWED=NO > results/test.log 2>&1; s=$?
  [ "$PART" = new ] && { kill -INT $r; wait $r; }
  grep -q "^Test Case.*started" results/test.log && break; echo "第 $i 次没能开始"; done
grep -hE "^NOTICE|^KEYS|^ARRIVE|^HAND|^EDGE|^ECHO|^VOICE|^MIDLINE|Test Case.*(passed|failed)|error: -|Executed" results/test.log | awk '/^EDGE/{print;next}{print substr($0,1,700)}'
xcrun xcresulttool export attachments --path "results/t$i.xcresult" --output-path screenshots/shots > /dev/null 2>&1
watch_end; touch $Q/stop; wait $snap; rm -rf $Q results/*.xcresult
exit $s
