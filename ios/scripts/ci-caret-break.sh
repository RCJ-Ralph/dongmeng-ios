#!/usr/bin/env bash
# 对照用：让密码框的光标每隔两次被收走一次，一半从外面收（系统那样），一半只把 `focused` 清空（我们的逻辑收）。改的只是测试机上的这一份，要正好换上两处，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - <<'P'
p='App/Views/Launch/LoginField.swift'
s=open(p,encoding='utf8',newline='').read(); crlf='\r\n' in s; s=s.replace('\r\n','\n')
for a,b in [
 ('            if parent.focused != parent.field { parent.focused = parent.field }\n            report(view)\n',
  '            if parent.focused != parent.field { parent.focused = parent.field }\n            report(view)\n            steal(view)\n'),
 ('        /// 字刚变时框里还没往左挪，等这一轮排完再量。\n',
  '        private static var count = 0\n        private func steal(_ view: UITextField) {\n            guard parent.mark == "signup.password" else { return }\n            Self.count += 1\n'
  '            let turn = Self.count\n            guard turn % 3 == 0 else { return }\n            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {\n'
  '                if turn % 6 == 0 { self.parent.focused = nil } else { view.resignFirstResponder() }\n            }\n        }\n\n        /// 字刚变时框里还没往左挪，等这一轮排完再量。\n'),
]:
    assert s.count(a)==1,(s.count(a),a); s=s.replace(a,b)
open(p,'w',encoding='utf8',newline='').write(s.replace('\n','\r\n') if crlf else s)
print('换上了 2 处')
P
git diff --stat -- App/Views/Launch/LoginField.swift || true
