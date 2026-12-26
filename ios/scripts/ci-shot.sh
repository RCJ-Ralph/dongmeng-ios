# 慢机器上 App 还没画出来就截到黑屏：文件特别小就等等再截。只在测试分支上。
xcrun simctl boot "$(cat .sim-udid)" 2>/dev/null || true
xcrun simctl bootstatus "$(cat .sim-udid)" -b >/dev/null
xcrun simctl launch "$(cat .sim-udid)" com.apple.Preferences >/dev/null 2>&1 || true
sleep 45
xcrun() {
  command xcrun "$@" || return
  if [ "${2:-}" = io ] && [ "${4:-}" = screenshot ]; then
    local f="${!#}" limit=72000 i
    case "$f" in */narrow-*) limit=29000 ;; esac
    for i in 1 2 3; do
      [ "$(stat -f%z "$f")" -gt "$limit" ] && break
      sleep 10; command xcrun "$@" || return
    done
  fi
}
