#!/usr/bin/env bash
# 在 CI 的 macOS 机器上编译模拟器版 App。选一台可用的 iPhone 模拟器，把 UDID 写进 .sim-udid。
set -euo pipefail

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys, re
# 截图要和 393×852 的 Figma 画板 1:1。iPhone 15 Pro / iPhone 16 是这个逻辑尺寸。
preferred = ["iPhone 15 Pro", "iPhone 16", "iPhone 15", "iPhone 14 Pro"]
devices = json.load(sys.stdin)["devices"]
best = None
for runtime, items in devices.items():
    if "iOS" not in runtime:
        continue
    version = tuple(int(x) for x in re.findall(r"\d+", runtime.split("iOS")[-1])[:2])
    for d in items:
        name = d["name"]
        if name not in preferred:
            continue
        score = (version, -preferred.index(name))
        if best is None or score > best[0]:
            best = (score, d["udid"], name, runtime)
if best is None:
    raise SystemExit("没有 393pt 宽的 iPhone 模拟器（需要 iPhone 15 Pro 或 iPhone 16）")
print(best[1])
print(best[2] + " / " + best[3], file=sys.stderr)
')
echo "$UDID" > .sim-udid

# Debug 才带 PREVIEW_BYPASS。不要改成 Release，否则 Appetize 上没有跳过登录，正式归档也不该带。
xcodebuild \
  -project LiveTrans.xcodeproj \
  -scheme LiveTrans \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "id=$UDID" \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  build | tee build.log | grep -E "error:|warning: .*(deprecated|unused)|BUILD (SUCCEEDED|FAILED)" || true

grep -q "BUILD SUCCEEDED" build.log
