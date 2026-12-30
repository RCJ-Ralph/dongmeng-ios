# 每拍完一屏记一行：屏名、打开用了几秒（到画出第一帧）、离上一屏一共几秒。
LT_OPENED=""; LT_LAST=$SECONDS
echo() {
  builtin echo "$@"
  case "${1:-}" in 截图：*)
    printf '%s\t%s\t%s\n' "${1#截图：}" "$LT_OPENED" "$((SECONDS - LT_LAST))" >> screenshots/times.tsv
    builtin echo "用时：打开 $LT_OPENED 秒，一共 $((SECONDS - LT_LAST)) 秒"
    LT_LAST=$SECONDS ;;
  esac
}
lt_times() {
  builtin echo "== 一共拍了 $(wc -l < screenshots/times.tsv | tr -d ' ') 屏，最慢的 15 屏（屏名、打开秒数、一共秒数）"
  sort -t "$(printf '\t')" -k3,3nr screenshots/times.tsv | head -15 || true
}
mkdir -p screenshots; : > screenshots/times.tsv
trap lt_times EXIT
