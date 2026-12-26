#!/usr/bin/env bash
# 诊断：打开主屏，崩了就用 lldb 打出调用栈。只在诊断分支上。
set -uo pipefail
BASE=$(cat .sim-udid); mkdir -p results
xcrun simctl boot "$BASE" 2>/dev/null || true
xcrun simctl bootstatus "$BASE" -b >/dev/null
APP=$(find build -name LiveTrans.app -path '*iphonesimulator*' | head -1); echo "app $APP"
xcrun simctl install "$BASE" "$APP"
cat > results/lt.py <<'PY'
import lldb
def dump(debugger, command, result, internal):
    p=debugger.GetSelectedTarget().GetProcess(); t=p.GetSelectedThread()
    print('state',p.GetState(),'stop',t.GetStopDescription(400),'frames',t.GetNumFrames(),flush=True)
    n=t.GetNumFrames(); f0=t.GetFrameAtIndex(0); fn=t.GetFrameAtIndex(n-1)
    print('stack used KB',(fn.GetSP()-f0.GetSP())//1024)
    def line(i):
        f=t.GetFrameAtIndex(i); e=f.GetLineEntry()
        return '%d sp-%dKB %s %s %s:%d'%(i,(fn.GetSP()-f.GetSP())//1024,f.GetModule().GetFileSpec().GetFilename(),(f.GetFunctionName() or '?')[:150],e.GetFileSpec().GetFilename(),e.GetLine())
    for i in range(min(45,n)): print(line(i))
    print('-----')
    big=sorted(((t.GetFrameAtIndex(i+1).GetSP()-t.GetFrameAtIndex(i).GetSP(),i) for i in range(n-1)),reverse=True)[:25]
    for s,i in big: print('BIG',s//1024,'KB',line(i))
    print('-----')
    for i in range(n):
        if 'LiveTrans' in (t.GetFrameAtIndex(i).GetModule().GetFileSpec().GetFilename() or ''): print('OURS',line(i))
PY
for screen in ${LT_DIAG_SCREENS:-main}; do
  echo "##### $screen"
  xcrun simctl terminate "$BASE" com.livetrans.ios 2>/dev/null
  pid=$(xcrun simctl launch --wait-for-debugger "$BASE" com.livetrans.ios -LTScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN | awk '{print $NF}')
  ( sleep 150; xcrun simctl terminate "$BASE" com.livetrans.ios ) & k=$!
  lldb --batch -p "$pid" -o "command script import results/lt.py" -o "command script add -f lt.dump lt" -o "continue" -o "lt" -k "lt" -o "quit" 2>&1 | grep -E "^(state|stack|[0-9]+ sp|BIG|OURS|-----)|stop reason|exited|Fatal|fatal" | cut -c1-330 | head -170
  kill $k 2>/dev/null
done
