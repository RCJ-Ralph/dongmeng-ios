#!/usr/bin/env bash
# 对照用：把滑动专注的规则改坏。core 只改核心包；ui 只改 App 里用到规则的那几行；size 是另外两处：往回看时正在看的那句变大，到点照开始等那一刻的句子滑；
# glide 是自己滑的途中手来过也不管：面对面照原来那句对准，单向接着滑回最新。
# 改的只是测试机上的这一份。每处都要正好换上一次，换不上就停。
set -euo pipefail
PY=$(command -v python3 || command -v python)
"$PY" - "$1" <<'P'
import sys
C='Packages/LiveTransCore/Sources/LiveTransCore/'; R=C+'SoloReading.swift'; W=C+'SoloSentence.swift'; N=C+'SoloNoticeMotion.swift'; H=C+'HeadphoneCapsule.swift'
core=[
 # 再远也不接着变淡
 (R,'        return 1 - 0.34 * min(1, distance) - min(0.14, max(0, distance - 1) * 0.025)\n','        return 1 - 0.34 * min(1, distance)\n'),
 # 圆键在边上一闪一闪
 (R,'away > (isOut ? Self.near : Self.far)','away > Self.far'),
 # 手指按着也算时间
 (R,'isListening && hasUnseen && !isBusy && !isDown ?','isListening && hasUnseen && !isBusy ?'),
 # 刻度越远等得越久，没有头
 (R,'0.058 * pow(min(14, abs(distance)), 0.82)','0.058 * pow(abs(distance), 0.82)'),
 # 在一半附近来回晃，连着震
 (R,'public static let back = 0.15','public static let back = 0.0'),
 # 收和升一个味道
 (C+'HandFeel.swift','        case .barDown: [.tap(0, 0.35, 0.3)]\n','        case .barDown: [.tap(0, 0.35, 0.7)]\n'),
 # 底栏沉得太急
 (C+'BarRest.swift','soloSoon: TimeInterval = 0.22','soloSoon: TimeInterval = 0.2'),
 # 停下来时还在翻旧的，没记住
 (C+'BarRest.swift','        guard reason != nil else { return false }\n        reason = .reading\n        return isAtLatest\n','        guard reason != nil else { return false }\n        return isAtLatest\n'),
 # 最后那一段不慢慢挪
 (C+'SoloStops.swift','            return high\n','            return min(rows[index].y, head)\n'),
 # 没排完也当排完了
 (C+'SoloStops.swift','        guard isWhole else {\n','        guard isWhole || !rows.isEmpty else {\n'),
 # 用回车换行
 (W,'public static let separator = "\\u{2028}"','public static let separator = "\\n"'),
 # 收小时宽度不跟着变
 (W,'width = mix(narrow, wide, big)','width = wide'),
 # 译文离原文的空当没算
 (W,' + mix(small.gap, large.gap, big)\n','\n'),
 # 换了条曲线
 (W,'(x1: 0.265, y1: 0.0, x2: 0.466, y2: 1.07)','(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1.0)'),
 # 整句改短了还在渐亮
 (W,'        } else if count < known {\n            runs = []\n        }\n','        }\n'),
 # 菜单打开时不收快
 (N,'        haste = goal.haste\n        if let held','        if let held'),
 # 不推耳机，直接压过去
 (N,'            if shift > 0, isSpread, apartSpring.value < Self.nearest {\n                apartSpring.value = Self.nearest\n                apartSpring.velocity = max(0, apartSpring.velocity)\n            }\n',''),
 # 灰的不等耳机说完
 (H,'        guard isOn, !isCovered, let front, !front.isCircle else { return front }\n        return nil\n','        return front\n'),
 # 面对面也冒出单向的耳机
 (H,'        guard let scene, scene == .solo else { return nil }\n','        guard scene != nil else { return nil }\n'),
 # 单向轻甩不管，交给系统
 (C+'SlideCarry.swift','        (turns || abs(fall) > 1) && ahead != 0 && abs(ahead) < reach\n','        false\n'),
 # 录音键和话筒不追底栏
 (C+'KeyFan.swift','focusTo: goal.trails ? sinkSpring.value : focusTo)','focusTo: focusTo)'),
]
K='App/Views/BrandKey/KeyStage.swift'; L='App/Views/Solo/SoloSubtitles.swift'
ui=[
 # 停下来，底栏不回来
 (K,'rest.soloEnded(isAtLatest: isAtLatest)','rest.soloEnded(isAtLatest: false)'),
 # 开着旁白也自己沉
 (K,'isSpoken: SoloSpoken.isOn, soon:','isSpoken: false, soon:'),
 # 滑动不震
 (K,'        feel = isSolo ? SlideFeel(isDown: isFocused) : nil\n','        feel = nil\n'),
 # 圆键不跟着底栏下去
 ('App/Views/Solo/SoloDown.swift','Self.barTop + Self.fall * max(0, keys.sink)','Self.barTop'),
 # 到点不回最新
 (L,'        glide(to: 0, duration: 0.62)\n',''),
 # 字由 App 带着滑时，照样摆到某一句的开头
 ('App/Views/FaceToFace/SplitRoll.swift','        if let y = roll.carriedTo {\n','        if false, let y = roll.carriedTo {\n'),
 # 单向松手时照上次排版的地方算停在哪
 ('App/Views/FaceToFace/SplitRoll.swift','from: current, rows: spots, reading: reading)','from: Double(first.y - first.top + inset), rows: spots, reading: reading)'),
 # 单向轻甩交给系统滑，底栏照收
 ('App/Views/FaceToFace/SplitRoll.swift','let isDropped: Bool = stops != nil &&','let isDropped: Bool = false &&'),
 # 来了新句子，正在看的不补位置
 (L,'            if roll.nudge(from: before, reading: topID) { return }\n',''),
 # 小字自己重新断行
 ('App/Views/Solo/SoloSentence.swift','        shown = SoloBreaks.joined(lines)\n','        shown = words.text\n'),
 # 单向没有耳机小圆
 ('App/Views/MainView.swift','ear: noticesWait ? nil : ears.soloEar(use: translator.headphones.use),','ear: nil,'),
]
size=[
 (L,'isLarge: index == 0, isCurrent: index == top','isLarge: index == top, isCurrent: index == top'),
 # 原来的写法：等的时候留着旧的句子，到点照它滑
 (L,'{ homeTicks += 1 }','{\n            guard scrubStart == nil, !roll.isMoving else { return }\n            glide(to: 0, duration: 0.62)\n        }'),
]
Q='App/Views/FaceToFace/SplitRoll.swift'
glide=[
 (Q,'        roll?.finish.touch()\n',''),
 (Q,'        guard !scrollView.isTracking else {\n','        guard true else {\n'),
 (Q,'        owed = 0\n        cancelCarry()\n        cancelRun()\n','        owed = 0\n        cancelCarry()\n'),
]
for path,old,new in {'core':core,'ui':ui,'size':size,'glide':glide}[sys.argv[1]]:
    b=open(path,'rb').read(); crlf=b'\r\n' in b; t=b.decode('utf-8').replace('\r\n','\n')
    if t.count(old)!=1: sys.exit('没换上：%s，找到 %d 处：%s'%(path,t.count(old),old.strip()[:60]))
    t=t.replace(old,new); open(path,'wb').write((t.replace('\n','\r\n') if crlf else t).encode('utf-8'))
    print('改了',path)
P
