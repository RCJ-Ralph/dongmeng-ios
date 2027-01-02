#!/usr/bin/env bash
# 对照用，改的只是测试机上的这一份，每处要正好换上一次，换不上就停。
# core：核心包里「该不该拦」总回不拦，开场落后多少都不补。off：App 里一次都不拦，别的都留着，刚拿到就卡 7 秒的要照样掉。
# steal：也一次都不拦（机器忙时故意收走的可能被当成卡出来的），再让密码框的光标每隔两次被收走一次，一半从外面收（系统那样），一半只把 `focused` 清空（我们的逻辑收）。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
def change(p,pairs):
    s=open(p,encoding='utf8',newline='').read(); crlf='\r\n' in s; s=s.replace('\r\n','\n')
    for a,b in pairs:
        assert s.count(a)==1,(s.count(a),a); s=s.replace(a,b)
    open(p,'w',encoding='utf8',newline='').write(s.replace('\n','\r\n') if crlf else s)
    print('换上了',len(pairs),'处',p)
k=sys.argv[1]; assert k in('core','off','steal'),k
if k=='core': change('Packages/LiveTransCore/Sources/LiveTransCore/CaretWatch.swift',[('    public mutating func keeps(at now: Double, touched: Double?) -> Bool {\n        guard let got else { return false }\n','    public mutating func keeps(at now: Double, touched: Double?) -> Bool {\n        guard let got, got < 0 else { return false }\n')]); change('Packages/LiveTransCore/Sources/LiveTransCore/OpeningClock.swift',[('        guard behind > Self.slack else { return dt }\n','        guard behind > .infinity else { return dt }\n')])
else: change('App/Design/CaretKeep.swift',[('        return watch.keeps(at: Self.now, touched: touched)\n','        return false\n')])
if k=='steal': change('App/Views/Launch/LoginField.swift',[
 ('            if parent.focused != parent.field { parent.focused = parent.field }\n            report(view)\n',
  '            if parent.focused != parent.field { parent.focused = parent.field }\n            report(view)\n            steal(view)\n'),
 ('        /// 字刚变时框里还没往左挪，等这一轮排完再量。\n',
  '        private static var count = 0\n        private func steal(_ view: UITextField) {\n            guard parent.mark == "signup.password" else { return }\n            Self.count += 1\n'
  '            let turn = Self.count\n            guard turn % 3 == 0 else { return }\n            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {\n'
  '                if turn % 6 == 0 { self.parent.focused = nil } else { view.resignFirstResponder() }\n            }\n        }\n\n        /// 字刚变时框里还没往左挪，等这一轮排完再量。\n'),
])
P
git diff --stat || true
