#!/usr/bin/env bash
# 启动模拟器，逐屏打开 App 并截图到 screenshots/。
set -euo pipefail

UDID=$(cat .sim-udid)
APP=build/Build/Products/Debug-iphonesimulator/LiveTrans.app
BUNDLE=com.livetrans.ios
mkdir -p screenshots

xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance dark
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"

# 重新打开 App，等它画出第一帧再往下走：测试机有时候很慢，固定等几秒会拍到启动图。
open_app() {
  local device=$1 drawn start=$SECONDS
  shift
  xcrun simctl terminate "$device" "$BUNDLE" 2>/dev/null || true
  drawn="$(xcrun simctl get_app_container "$device" "$BUNDLE" data)/tmp/drawn"
  rm -f "$drawn"
  xcrun simctl launch "$device" "$BUNDLE" "$@" -LTDrawn
  for _ in $(seq 1 200); do
    if [ -f "$drawn" ]; then break; fi
    sleep 0.2
  done
  if [ ! -f "$drawn" ]; then echo "::warning::等了 $((SECONDS - start)) 秒还没画出来：$*"; fi
  if [ $((SECONDS - start)) -gt 4 ]; then echo "打开得慢：$((SECONDS - start)) 秒"; fi
  sleep 3
}

# main：单向空闲主屏，底部是一条底栏。main-arc：刚打开 App 的弧形底。main-dial：语言转盘打开（中文环境，目标语言为英语）。
# main-f2f：面对面空闲（466:32400）。main-f2f-dial：面对面面板展开选目标语言（和单向转盘同一套）。
# 截图模式的可用语言固定为内置四种（中、英、法、越），不联网；没开通的语言画成 #4A4946。
# main-dial-disabled / main-f2f-dial-disabled：置灰态，目标语言停在法语，邻居多是灰色。
# welcome-at-N / opening-at-N / login-at-N：没登录的开场和登录页、已登录的开场、登录到主页的第 N 毫秒，和画板 LaunchFull 对照。
# main-switch-N / main-switch-back-N：单向翻译切到面对面、切回来的第 N 帧（每帧 1/60 秒），和画板逐帧对照。
# solo-lines-N-…：单向翻译的字幕，后面接什么见 App 里的 `SoloScreenshot`。
# main-notice-connecting / -mic / -error / -f2f：顶栏提示胶囊（连接中、没给麦克风权限 21:17876、启动失败、面对面对话中启动失败）。
# main-f2f-arc：刚切进面对面，底部是弧形。main-notice 的其余几种：面对面我方这边的状态胶囊（2026-12-25 定稿）。
# main-notice-split-N / main-notice-melt-N：胶囊从菜单键分裂出来、融回去的第 N 帧（每帧 1/60 秒），和画板逐帧对照。
# main-key-recording / main-key-dim / main-f2f-key-recording：底栏录音键固定在录音中（20:3959），呼吸光环冻结在 t=0（100%）/ t=1.6（15%）。
# main-dial / main-f2f-dial 要和 Figma 原稿逐像素对照，原稿里 27 种都是可选的，所以这两屏开 27 种（只在 DEBUG 包里有这个开关）。
for screen in welcome email welcome-at-400 welcome-at-1000 welcome-at-1700 welcome-at-3200 opening-at-600 opening-at-1900 opening-at-2300 login-at-1700 login-at-2500 login-at-2900 main main-dial main-f2f main-f2f-dial main-dial-disabled main-f2f-dial-disabled main-arc main-switch-6 main-switch-20 main-switch-26 main-switch-32 main-switch-38 main-switch-44 main-switch-56 main-switch-76 main-switch-back-4 main-switch-back-10 main-switch-back-18 main-switch-back-26 main-switch-back-34 main-switch-back-42 main-switch-back-54 main-notice-connecting main-notice-mic main-notice-error main-notice-f2f main-key-recording main-key-dim main-f2f-key-recording main-f2f-arc main-notice-saved main-notice-cut main-notice-text main-notice-offline main-notice-timeout main-notice-unavailable main-notice-busy main-notice-unknown main-notice-device main-notice-ended main-notice-denied main-notice-login main-notice-disabled main-notice-usage80 main-notice-usage90 main-notice-usage100 main-notice-expired main-notice-ending main-notice-cloudfull main-notice-dial main-notice-arc main-notice-split-10 main-notice-split-16 main-notice-split-22 main-notice-split-30 main-notice-melt-10 main-notice-melt-16; do
  extra=()
  case "$screen" in main-arc|main-dial|main-f2f-dial|main-notice-dial) extra=(-LTSpeechLanguages all) ;; esac
  open_app "$UDID" -LTScreen "$screen" ${extra[@]+"${extra[@]}"} -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
  xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/$screen.png"
  echo "截图：$screen"
done

# 设计稿还没出、先照师兄安卓端结构用原生控件顶上的几屏（示例数据，不联网）。
# usage-*：用量统计（画布 C 版），示例数据和画布同一个种子、同一天（2026-12-16），和画布逐屏对照。
for screen in side-menu side-menu-solo side-menu-solo-rec side-menu-face side-menu-face-rec side-menu-face-timeout side-menu-face-focus side-menu-face-focus-rec side-menu-search side-menu-search-none account account-usage usage-stats usage-stats-day usage-lang usage-lang-day account-security account-devices account-settings plans history archive-day archive-record archive-search archive-year archive-move projects project-page project-new solo-lines-0-say solo-lines-1 solo-lines-3 solo-lines-7 solo-lines-7-wait solo-lines-7-rec solo-lines-7-rec-offline solo-lines-7-rec-ending solo-lines-7-dial solo-lines-24 solo-lines-24-at5 solo-lines-24-at23 solo-lines-7-long solo-lines-7-longpast-at2 solo-lines-0-focus solo-lines-7-focus solo-lines-7-focus-say solo-lines-7-focus-rec solo-lines-24-focus-at5 solo-lines-7-long-focus solo-lines-7-focus-rec-offline solo-lines-7-focus-device solo-lines-7-focus-usage90 solo-lines-7-device solo-lines-7-rec-hour solo-lines-7-focus-rec-hour f2f-lines-7-rec-dial f2f-lines-7-rec-hour f2f-lines-7-focus-rec-fan f2f-lines-7-focus-rec-hour f2f-lines-7-focus-rec-timeout f2f-lines-7-focus-rec-usage90-circle f2f-split f2f-split-far f2f-lines-1 f2f-lines-3 f2f-lines-7 f2f-lines-24 f2f-lines-24-at5 f2f-lines-24-at11 f2f-lines-24-at23 f2f-lines-7-long f2f-lines-7-longpast-at2 f2f-lines-1-long f2f-lines-7-offline f2f-lines-7-usage90-circle f2f-lines-7-timeout-dial f2f-lines-0 f2f-lines-0-rec f2f-lines-0-linking f2f-lines-0-failed f2f-lines-7-near f2f-lines-7-far f2f-lines-7-near-offer f2f-lines-7-near-lock f2f-lines-7-far-lock f2f-lines-7-far-lock-rec f2f-lines-7-near-slide f2f-lines-7-near-snap f2f-lines-7-near-touch f2f-lines-7-near-melt f2f-lines-7-far-offer f2f-lines-7-far-snap f2f-lines-7-far-melt f2f-lines-7-rec f2f-lines-7-fan f2f-lines-7-fan-timeout f2f-lines-7-hold f2f-lines-7-push f2f-lines-0-focus f2f-lines-7-focus f2f-lines-24-focus-at5 f2f-lines-7-long-focus f2f-lines-7-focus-fan f2f-lines-7-focus-fan-timeout f2f-lines-7-focus-hold f2f-lines-7-focus-push f2f-lines-7-focus-timeout f2f-lines-7-focus-device f2f-lines-7-focus-saved f2f-lines-7-focus-usage90-circle f2f-lines-7-focus-near f2f-lines-7-focus-far f2f-lines-7-focus-near-offer f2f-lines-7-focus-near-snap f2f-lines-7-focus-near-lock f2f-lines-7-focus-denied f2f-lines-7-focus-rec; do
  extra=()
  case "$screen" in f2f-lines-*-dial|solo-lines-*-dial) extra=(-LTSpeechLanguages all) ;; esac
  open_app "$UDID" -LTScreen "$screen" ${extra[@]+"${extra[@]}"} -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
  xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/$screen.png"
  echo "截图：$screen"
done

# 录一段弹出设置的视频（主屏启动 2.5 秒后自动弹出），逐帧看弹窗是不是冲过头再落回，还是掉帧。
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl launch "$UDID" "$BUNDLE" -LTScreen main -LTOpenSettings -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
xcrun simctl io "$UDID" recordVideo --codec=h264 --force screenshots/settings-sheet.mp4 &
REC=$!
sleep 6
kill -INT "$REC"
wait "$REC" || true
echo "录屏：settings-sheet.mp4"

# 英文界面的面对面：刻度尺用英文名、按英文名排序。
for screen in main-f2f main-f2f-dial; do
  open_app "$UDID" -LTScreen "$screen" -LTSpeechLanguages all -AppleLanguages "(en)" -AppleLocale en_US
  xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/$screen-en.png"
  echo "截图：$screen-en"
done

# 阿拉伯语从右往左写：提示和字幕靠右，圆圈仍在左边一列。
for screen in f2f-lines-0-rec f2f-lines-7; do
  open_app "$UDID" -LTScreen "$screen" -LTLanguage ar -LTSpeechLanguages all -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
  xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/$screen-ar.png"
  echo "截图：$screen-ar"
done

# 自定义页和主页的翻译卡胶囊，几张卡用 -LTCards 给；custom-swipe-N 是第二张左滑到 N 停住。
for entry in "custom 1" "custom 3" "custom 8" "custom 12" "custom-add 3" "custom-swipe-28 3" "custom-swipe-64 3" "main-cards 2" "main-cards 4" "main-cards 8" "main-cards 12" "main-f2f-cards 8"; do
  set -- $entry
  open_app "$UDID" -LTScreen "$1" -LTCards "$2" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
  xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/$1-$2.png"
  echo "截图：$1-$2"
done

# 不带 -LTScreen，只靠 -skipLogin 进主屏，确认预览访客这条路是通的。
open_app "$UDID" -skipLogin -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
xcrun simctl io "$UDID" screenshot --type=png --mask=ignored "screenshots/preview-skip.png"
echo "截图：preview-skip"
cp screenshots/main.png screenshots/main-idle.png
cp screenshots/main-dial.png screenshots/dial-open.png

# 375 宽的窄屏（iPhone 13 mini、SE）：最长的几种胶囊、两种专注界面、菜单都要放得下。没有这种模拟器就跳过，不影响别的。
NARROW=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
names = ["iPhone 13 mini", "iPhone 12 mini", "iPhone SE (3rd generation)"]
found = [d for items in json.load(sys.stdin)["devices"].values() for d in items if d["name"] in names]
print(min(found, key=lambda d: names.index(d["name"]))["udid"] if found else "")
')
if [ -z "$NARROW" ]; then
  RUNTIME=$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if "iOS" in r["identifier"]][-1])')
  NARROW=$(xcrun simctl create narrow "iPhone 13 mini" "$RUNTIME" 2>/dev/null || xcrun simctl create narrow "iPhone SE (3rd generation)" "$RUNTIME" 2>/dev/null || true)
fi
if [ -n "$NARROW" ]; then
  xcrun simctl shutdown "$UDID" || true
  xcrun simctl boot "$NARROW" || true
  xcrun simctl bootstatus "$NARROW" -b
  xcrun simctl ui "$NARROW" appearance dark
  xcrun simctl install "$NARROW" "$APP"
  narrow=(main main-f2f main-dial f2f-lines-7-focus f2f-lines-7-focus-fan f2f-lines-7-focus-rec-hour f2f-lines-7-focus-rec-hour-device solo-lines-7-focus solo-lines-7-focus-rec-hour side-menu-solo side-menu-face side-menu-search)
  for notice in device denied cut unavailable login disabled usage100 cloudfull cardsfull ended timeout; do
    narrow+=("f2f-lines-7-focus-$notice" "f2f-lines-7-$notice" "solo-lines-7-$notice")
  done
  for screen in "${narrow[@]}"; do
    open_app "$NARROW" -LTScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
    xcrun simctl io "$NARROW" screenshot --type=png --mask=ignored "screenshots/narrow-$screen.png"
    echo "截图：narrow-$screen"
  done
fi
