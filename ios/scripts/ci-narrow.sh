#!/usr/bin/env bash
# 只拍 ci-screenshots.sh 最后那一段：375 宽的窄屏。
set -euo pipefail
awk '/^xcrun simctl boot "\$UDID"/{skip=1} /^# 重新打开 App/{skip=0} /^# main：/{skip=1} /^# 375 宽的窄屏/{skip=0} !skip' scripts/ci-screenshots.sh > "$RUNNER_TEMP/narrow.sh"
grep -c . "$RUNNER_TEMP/narrow.sh"
cd "$PWD"; bash "$RUNNER_TEMP/narrow.sh"
