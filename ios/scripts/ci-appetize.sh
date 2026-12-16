#!/usr/bin/env bash
# 把模拟器 .app 打成 zip，上传到 Appetize。
# 同一个 bundle id 只建一次，之后都更新这一份，公开链接不变。
# 没配 APPETIZE_API_TOKEN 就跳过；令牌无效则失败并写明原因。
set -euo pipefail

BUNDLE=com.livetrans.ios
SUMMARY="${GITHUB_STEP_SUMMARY:-}"

note() {
  echo "$1"
  if [[ -n "$SUMMARY" ]]; then
    echo "$1" >> "$SUMMARY"
  fi
}

if [[ -z "${APPETIZE_API_TOKEN:-}" ]]; then
  note "未配置 APPETIZE_API_TOKEN，跳过 Appetize 上传。"
  exit 0
fi

APP_DIR="build/Build/Products/Debug-iphonesimulator/LiveTrans.app"
if [[ ! -d "$APP_DIR" ]]; then
  echo "::error::找不到 ${APP_DIR}，无法上传 Appetize。"
  exit 1
fi

WORKDIR=$(mktemp -d)
ZIP="$WORKDIR/LiveTrans.zip"
(
  cd "$(dirname "$APP_DIR")"
  zip -qry -X "$ZIP" "$(basename "$APP_DIR")"
)

auth_fail() {
  echo "::error::Appetize 令牌无效（HTTP $1）。请检查仓库 secret APPETIZE_API_TOKEN。"
  exit 1
}

api() {
  local method="$1" url="$2" out="$3"
  shift 3
  curl -sS -X "$method" -o "$out" -w "%{http_code}" \
    -H "X-API-KEY: ${APPETIZE_API_TOKEN}" \
    "$@" \
    "$url"
}

KEY="${APPETIZE_PUBLIC_KEY:-}"
if [[ -z "$KEY" ]]; then
  code=$(api GET "https://api.appetize.io/v2/apps?platform=ios&appId=${BUNDLE}&limit=5" /tmp/appetize-lookup.json || true)
  if [[ "$code" == "401" || "$code" == "403" ]]; then
    auth_fail "$code"
  fi
  if [[ "$code" == "200" ]]; then
    KEY=$(python3 - << 'PY'
import json
payload = json.load(open("/tmp/appetize-lookup.json"))
apps = payload.get("apps") or payload.get("data") or []
if isinstance(payload, dict) and payload.get("latestBuild"):
    apps = [payload]
for app in apps:
    bundle = app.get("bundle") or app.get("appId") or ""
    platform = (app.get("platform") or "ios").lower()
    if bundle == "com.livetrans.ios" and platform == "ios":
        key = app.get("publicKey") or (app.get("latestBuild") or {}).get("id") or ""
        if key:
            print(key)
            break
PY
)
  elif [[ "$code" != "404" ]]; then
    echo "查找已有应用时 Appetize 返回 HTTP $code，改为新建。"
  fi
fi

if [[ -n "$KEY" ]]; then
  echo "更新已有 Appetize 应用 $KEY"
  UPLOAD_URL="https://api.appetize.io/v1/apps/${KEY}"
else
  echo "账号里还没有 ${BUNDLE}，新建 Appetize 应用。"
  UPLOAD_URL="https://api.appetize.io/v1/apps"
fi

code=$(api POST "$UPLOAD_URL" /tmp/appetize-upload.json \
  -F "file=@${ZIP};type=application/zip" \
  -F "platform=ios" \
  -F "note=livetrans-ios ${GITHUB_SHA:-local}" \
  -F "appPermissions.run=public") || true

if [[ -z "$code" ]]; then
  echo "::error::无法连接 Appetize，上传没有返回状态码。"
  exit 1
fi
if [[ "$code" == "401" || "$code" == "403" ]]; then
  auth_fail "$code"
fi
if [[ "$code" != "200" && "$code" != "201" ]]; then
  echo "::error::Appetize 上传失败（HTTP $code）。"
  python3 - << 'PY'
import pathlib
text = pathlib.Path("/tmp/appetize-upload.json").read_text(errors="replace")
print(text[:1500])
PY
  exit 1
fi

KEY=$(python3 - << 'PY'
import json
payload = json.load(open("/tmp/appetize-upload.json"))
print(payload.get("publicKey") or (payload.get("latestBuild") or {}).get("id") or "")
PY
)
if [[ -z "$KEY" ]]; then
  echo "::error::Appetize 上传成功了，但响应里没有 publicKey。"
  exit 1
fi

LINK="https://appetize.io/app/${KEY}"
echo "::notice title=Appetize::${LINK}"
note "Appetize：${LINK}"
rm -rf "$WORKDIR"
