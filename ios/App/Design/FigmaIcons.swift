import SwiftUI

/// Lucide 图标（ISC）。
/// Copyright (c) Lucide Contributors. Feather portions Copyright (c) Cole Bemis.
/// Permission to use, copy, modify, and/or distribute this software for any
/// purpose with or without fee is hereby granted, provided that the above
/// copyright notice and this permission notice appear in all copies.
enum FigmaIcon {
    /// 把 SVG path 画进给定矩形。描边宽度按 viewBox 等比缩放，圆头圆角。
    struct Stroke: View {
        var draws: [String]
        var viewBox: CGSize
        var stroke: CGFloat
        var color: Color = LT.Color.icon

        var body: some View {
            Canvas { context, size in
                let scale = size.width / viewBox.width
                let transform = CGAffineTransform(scaleX: scale, y: scale)
                let style = StrokeStyle(lineWidth: stroke * scale, lineCap: .round, lineJoin: .round)
                for d in draws {
                    context.stroke(SVGPath.parse(d).applying(transform), with: .color(color), style: style)
                }
            }
            .aspectRatio(viewBox.width / viewBox.height, contentMode: .fit)
        }
    }

    struct Fill: View {
        var draws: [String]
        var viewBox: CGSize
        var color: Color

        var body: some View {
            Canvas { context, size in
                let transform = CGAffineTransform(scaleX: size.width / viewBox.width, y: size.height / viewBox.height)
                var path = Path()
                for d in draws {
                    path.addPath(SVGPath.parse(d))
                }
                context.fill(path.applying(transform), with: .color(color))
            }
            .aspectRatio(viewBox.width / viewBox.height, contentMode: .fit)
        }
    }

    /// 393 画板上的菜单图标：24 的 viewBox 画成 26pt，线宽 2。
    static func menu(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M15 12H3", "M17 18H3", "M21 6H3"], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }

    /// Lucide `circle-dot`（Figma `Icon/CircleDot` 800:32611）：24 的 viewBox，外圆 r 10、中心点 r 1，线宽 2。
    /// 状态胶囊「开始录音」键用。SVGPath 不支持圆弧，这里直接画圆。
    static func circleDot(color: Color = LT.Color.icon) -> some View {
        Canvas { context, size in
            let scale = size.width / 24
            let center = CGPoint(x: 12 * scale, y: 12 * scale)
            let style = StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round)
            for radius in [CGFloat(10), 1] {
                let r = radius * scale
                let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
                context.stroke(circle, with: .color(color), style: style)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// 532 组件导出的尺寸已经是 393 上的 pt，调用方乘屏幕宽 / 393。
    static func swap(color: Color = LT.Color.icon, stroke: CGFloat = 1.47744) -> some View {
        Stroke(draws: [
            "M5.90977 2.21617L2.95489 5.17105L5.90977 8.12594",
            "M2.95489 5.17105H14.7744",
            "M11.8195 15.5132L14.7744 12.5583L11.8195 9.60338",
            "M14.7744 12.5583H2.95489",
        ], viewBox: CGSize(width: 17.7293, height: 17.7293), stroke: stroke, color: color)
    }

    static func folder() -> some View {
        Stroke(draws: [
            "M16.0056 16.0056C16.4301 16.0056 16.8372 15.837 17.1374 15.5368C17.4376 15.2367 17.6062 14.8296 17.6062 14.4051V6.40226C17.6062 5.97776 17.4376 5.57065 17.1374 5.27049C16.8372 4.97032 16.4301 4.80169 16.0056 4.80169H9.68341C9.41573 4.80432 9.15166 4.73976 8.91538 4.61393C8.6791 4.4881 8.47815 4.30502 8.33093 4.08144L7.68271 3.1211C7.53697 2.8998 7.33856 2.71814 7.1053 2.59243C6.87204 2.46672 6.61122 2.40089 6.34624 2.40085H3.20113C2.77663 2.40085 2.36952 2.56948 2.06936 2.86964C1.76919 3.1698 1.60056 3.57691 1.60056 4.00141V14.4051C1.60056 14.8296 1.76919 15.2367 2.06936 15.5368C2.36952 15.837 2.77663 16.0056 3.20113 16.0056H16.0056Z",
        ], viewBox: CGSize(width: 19.2068, height: 19.2068), stroke: 1.47744)
    }

    /// 面对面轮流说话的话筒（Lucide Mic，ISC 许可；弧线换成三次贝塞尔）。24 画板，
    /// 线宽 1.846 = 画到 19.207 大时 1.477，和文件夹图标一样粗。
    static func mic(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M12 2C10.3431 2 9 3.34315 9 5V12C9 13.6569 10.3431 15 12 15C13.6569 15 15 13.6569 15 12V5C15 3.34315 13.6569 2 12 2Z",
            "M19 10V12C19 15.866 15.866 19 12 19C8.13401 19 5 15.866 5 12V10",
            "M12 19V22",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 1.846, color: color)
    }

    /// 设置里的左手开关（Lucide Hand，弧线换成三次贝塞尔）。24 画板，线宽 2。
    static func hand(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M18 11V6C18 4.9 17.1 4 16 4C14.9 4 14 4.9 14 6",
            "M14 10V4C14 2.9 13.1 2 12 2C10.9 2 10 2.9 10 4V6",
            "M10 10.5V6C10 4.9 9.1 4 8 4C6.9 4 6 4.9 6 6V14",
            "M18 8C18 6.9 18.9 6 20 6C21.1 6 22 6.9 22 8V14C22 18.42 18.42 22 14 22H12C9.2 22 7.5 21.14 6.01 19.66L2.41 16.06C1.69 15.27 1.72 14.06 2.47 13.3C3.23 12.53 4.45 12.49 5.24 13.24L7 15",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }

    /// 提示胶囊「麦克风权限已关闭」（Figma `20:5921`，Lucide MicOff）。24 画板，线宽 2。
    static func micOff(color: Color = LT.Color.accent) -> some View {
        Stroke(draws: [
            "M2 2L22 22",
            "M18.89 13.23C18.96 12.82 19 12.41 19 12L19 10",
            "M5 10L5 12C4.98 13.4 5.38 14.77 6.15 15.94C6.92 17.11 8.02 18.03 9.31 18.56C10.6 19.1 12.02 19.24 13.39 18.96C14.77 18.68 16.02 18 17 17",
            "M15 9.34L15 5C15 4.33 14.77 3.68 14.35 3.15C13.93 2.62 13.34 2.25 12.68 2.1C12.03 1.95 11.34 2.02 10.73 2.3C10.12 2.59 9.62 3.07 9.32 3.67",
            "M9 9L9 12C9 12.59 9.18 13.17 9.51 13.67C9.84 14.16 10.3 14.54 10.85 14.77C11.4 15 12 15.06 12.58 14.94C13.17 14.82 13.7 14.54 14.12 14.12",
            "M12 19L12 22",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }

    /// 断网（Figma `Icon / WifiOff`，Lucide WifiOff，弧线换成三次贝塞尔）。24 画板，线宽 2。
    static func wifiOff(color: Color = LT.Color.accent) -> some View {
        Stroke(draws: [
            "M12 20L12.01 20",
            "M8.5 16.429C10.44 14.52 13.56 14.52 15.5 16.43",
            "M5 12.859C6.42 11.47 8.22 10.53 10.17 10.17",
            "M19 12.859C18.4 12.27 17.72 11.76 16.99 11.34",
            "M2 8.82C3.24 7.71 4.65 6.82 6.18 6.18",
            "M22 8.82C18.92 6.06 14.83 4.7 10.71 5.06",
            "M2 2L22 22",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }

    /// 其他出错（Lucide CircleAlert）。Figma 没给通用的出错图标，**待设计确认**。
    static func circleAlert(color: Color = LT.Color.accent) -> some View {
        Stroke(draws: [
            "M22 12C22 17.523 17.523 22 12 22C6.477 22 2 17.523 2 12C2 6.477 6.477 2 12 2C17.523 2 22 6.477 22 12Z",
            "M12 8L12 12",
            "M12 16L12.01 16",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 2, color: color)
    }

    /// 单向模式键的图标。
    enum BroadcastButton {
        static let icon = [
            "M37.7794 31.2794C37.7794 34.271 35.3543 36.6961 32.3628 36.6961C29.3712 36.6961 26.9461 34.271 26.9461 31.2794C26.9461 28.2879 29.3712 25.8628 32.3628 25.8628C35.3543 25.8628 37.7794 28.2879 37.7794 31.2794Z",
            "M41.0294 45.3628C41.0294 43.0642 40.1164 40.8598 38.491 39.2345C36.8657 37.6092 34.6613 36.6961 32.3628 36.6961C30.0642 36.6961 27.8598 37.6092 26.2345 39.2345C24.6092 40.8598 23.6961 43.0642 23.6961 45.3628",
            "M40.4878 28.2461C41.2339 29.0803 41.6464 30.1603 41.6464 31.2794C41.6464 32.3986 41.2339 33.4786 40.4878 34.3128",
            "M43.8461 25.4294C45.2632 27.0488 46.0443 29.1276 46.0443 31.2794C46.0443 33.4313 45.2632 35.5101 43.8461 37.1294",
        ]
    }
}

/// 记录前面的模式图标（画板 MenuKindPair，2026-12-26 Ralph 定）：面对面是两个完整的人，单向是一个人加两道声波。
/// 都画在 19.2 见方的格子里，两种的头顶和肩底对齐。只是画，旁白由所在的行读出模式。
struct ModeIcon: View {
    static let box: CGFloat = 19.2
    let isFaceToFace: Bool
    var color: SwiftUI.Color = LT.Color.chevron
    var lineWidth: CGFloat = 1.48

    var body: some View {
        Canvas { context, size in
            let s = size.width / Self.box
            let path = (isFaceToFace ? Self.pair : Self.broadcast).applying(CGAffineTransform(scaleX: s, y: s))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth * s, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// 两个人：头是 r 2.7 的圆，肩是 r 3.7 的半圆，中间留空。底栏的「面对面」键也用它。
    static let pair: Path = {
        var path = Path()
        for x: CGFloat in [4.75, 14.45] {
            path.addEllipse(in: CGRect(x: x - 2.7, y: 3.9, width: 5.4, height: 5.4))
            let r: CGFloat = 3.7, k = r * 0.5523, base: CGFloat = 15.9
            path.move(to: CGPoint(x: x - r, y: base))
            path.addCurve(to: CGPoint(x: x, y: base - r), control1: CGPoint(x: x - r, y: base - k), control2: CGPoint(x: x - k, y: base - r))
            path.addCurve(to: CGPoint(x: x + r, y: base), control1: CGPoint(x: x + k, y: base - r), control2: CGPoint(x: x + r, y: base - k))
        }
        return path
    }()

    /// 单向播报键的原图标，缩到人和肩一样高，左上角放在 (1.35, 2.4)。
    static let broadcast: Path = {
        let k: CGFloat = 0.7385
        var path = Path()
        for d in FigmaIcon.BroadcastButton.icon { path.addPath(SVGPath.parse(d)) }
        return path.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: 1.35 - 23.6961 * k, ty: 2.4 - 25.8628 * k))
    }()
}

enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        var index = d.startIndex
        var cx: CGFloat = 0
        var cy: CGFloat = 0
        func skip() {
            while index < d.endIndex, d[index] == " " || d[index] == "," { index = d.index(after: index) }
        }
        func number() -> CGFloat {
            skip()
            let start = index
            if index < d.endIndex, d[index] == "-" || d[index] == "+" { index = d.index(after: index) }
            while index < d.endIndex, d[index].isNumber || d[index] == "." { index = d.index(after: index) }
            return CGFloat(Double(d[start..<index]) ?? 0)
        }
        while index < d.endIndex {
            skip()
            if index >= d.endIndex { break }
            let command = d[index]
            guard command.isLetter else { break }
            index = d.index(after: index)
            switch command {
            case "M":
                cx = number(); cy = number()
                path.move(to: CGPoint(x: cx, y: cy))
            case "L":
                cx = number(); cy = number()
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "H":
                cx = number()
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "V":
                cy = number()
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "C":
                let c1 = CGPoint(x: number(), y: number())
                let c2 = CGPoint(x: number(), y: number())
                cx = number(); cy = number()
                path.addCurve(to: CGPoint(x: cx, y: cy), control1: c1, control2: c2)
            case "Q":
                let bend = CGPoint(x: number(), y: number())
                cx = number(); cy = number()
                path.addQuadCurve(to: CGPoint(x: cx, y: cy), control: bend)
            case "Z":
                path.closeSubpath()
            default:
                break
            }
        }
        return path
    }
}
