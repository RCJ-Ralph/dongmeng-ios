#!/usr/bin/env bash
# 冷启动停很久、点「项目」停很久：每遍重新开机、清磁盘缓存马上跑，App 自己记主线程停多久、停在哪。只取证，不判过不过。
set -uo pipefail
U=$(cat .sim-udid); mkdir -p screenshots results
M=App/History/ArchiveMonthView.swift
if [ "$PART" = six ]; then sed -i '' 's/@State private var reach = 0$/@State private var reach = 3/' $M; grep -q 'reach = 3$' $M || { echo 没换成; exit 1; }; fi
grep -n 'private var reach' $M
b() { xcodebuild build-for-testing -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > results/build.log 2>&1; }
b || { xcodebuild -downloadComponent MetalToolchain > results/metal.log 2>&1; b; } || { grep "error:" results/build.log | sort -u | head; exit 1; }
xcrun simctl bootstatus "$U" -b >/dev/null
one() {
  local n=$1-$2 w l from
  xcrun simctl shutdown "$U" >/dev/null 2>&1; sudo -n purge; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b >/dev/null
  xcrun simctl spawn "$U" log stream --style compact --predicate 'subsystem == "lt.diag"' > results/diag-$n.log 2>&1 & l=$!
  ( while :; do echo "$(date -u +%T) $(uptime | sed 's/.*averages: //') $(vm_stat | awk '/Pageins|Swapins/{printf "%s%s ",$1,$NF}')"; sleep 10; done > results/load-$n.txt ) & w=$!
  echo "== $n 开始 $(date -u +%T) $(uptime | sed 's/.*load/load/')"
  xcodebuild test-without-building -project LiveTrans.xcodeproj -scheme LiveTrans -configuration Debug -destination "id=$U" -derivedDataPath build -only-testing:LiveTransUITests/InteractionTests/$1 CODE_SIGNING_ALLOWED=NO > results/ui-$n.log 2>&1
  sleep 2; kill $l $w 2>/dev/null
  grep -E "Test Case.*(passed|failed)|error: -" results/ui-$n.log | cut -c1-260
  echo "   主线程停过：$(grep -o '主线程停了 [0-9.]*' results/diag-$n.log | awk '{print $2}' | sort -rn | head -8 | tr '\n' ' ')"
  tail -1 results/load-$n.txt
  # 停过 5 秒以上的，把那一段里各份栈最里面几层数出来
  python3 - results/diag-$n.log <<'PY'
import re,sys,collections
S=[];cur=None
for l in open(sys.argv[1],errors='replace'):
    m=re.search(r'ASK (-?[\d.]+) (.*)',l)
    if not m: continue
    t,s=float(m[1]),m[2].strip()
    k=re.match(r'栈 (\d+) (.*)',s)
    if k:
        if k[1]=='0': cur=[]; S.append((t,cur))
        if cur is not None: cur.append(k[2])
    e=re.match(r'主线程停了 ([\d.]+)',s)
    if e and float(e[1])>5:
        a=[c for u,c in S if t-float(e[1])-.5<=u<=t]
        print('   -- 停 %s 秒，到 %.1f 秒为止，%d 份栈'%(e[1],t,len(a)))
        for n,c in collections.Counter(' < '.join(x[:60] for x in f[:5]) for f in a).most_common(4): print('     ',c,n)
        app=collections.Counter(next((x for x in f if x.startswith('LiveTrans')),'没有 App 代码')[:150] for f in a)
        print('      App 里：',app.most_common(3))
PY
}
for k in 1 2 3 4; do one testSavedNoticeWaitsUnderPages $k; done
exit 0
