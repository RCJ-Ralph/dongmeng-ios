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
    static func swap() -> some View {
        Stroke(draws: [
            "M5.90977 2.21617L2.95489 5.17105L5.90977 8.12594",
            "M2.95489 5.17105H14.7744",
            "M11.8195 15.5132L14.7744 12.5583L11.8195 9.60338",
            "M14.7744 12.5583H2.95489",
        ], viewBox: CGSize(width: 17.7293, height: 17.7293), stroke: 1.47744)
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

    /// 单向模式键。圆环按产品决定用图标色，不用橙色。
    struct BroadcastButton: View {
        var showsRing = true

        var body: some View {
            Canvas { context, size in
                let s = size.width / 63.4323
                let c = CGPoint(x: 31.7162 * s, y: 31.7162 * s)
                let r = 29.8694 * s
                let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                context.fill(circle, with: .color(LT.Color.pressed))
                if showsRing {
                    context.stroke(circle, with: .color(LT.Color.icon), style: StrokeStyle(lineWidth: 3.69361 * s))
                }
                // 导出的路径包围盒比画面上的字形大约 1.31 倍，并且不在圆心上。
                // 缩到实测字形 18.0×16.3，再挪到按键圆心。
                let k: CGFloat = 0.76
                let a = k * s
                let tx = (31.7162 - k * 34.87) * s
                let ty = (31.7162 - k * 35.40) * s + 0.45 * s
                let transform = CGAffineTransform(scaleX: a, y: a).translatedBy(x: tx / a, y: ty / a)
                let style = StrokeStyle(lineWidth: 1.47744 * a, lineCap: .round, lineJoin: .round)
                for d in Self.icon {
                    context.stroke(SVGPath.parse(d).applying(transform), with: .color(LT.Color.icon), style: style)
                }
            }
            .aspectRatio(1, contentMode: .fit)
        }

        static let icon = [
            "M37.7794 31.2794C37.7794 34.271 35.3543 36.6961 32.3628 36.6961C29.3712 36.6961 26.9461 34.271 26.9461 31.2794C26.9461 28.2879 29.3712 25.8628 32.3628 25.8628C35.3543 25.8628 37.7794 28.2879 37.7794 31.2794Z",
            "M41.0294 45.3628C41.0294 43.0642 40.1164 40.8598 38.491 39.2345C36.8657 37.6092 34.6613 36.6961 32.3628 36.6961C30.0642 36.6961 27.8598 37.6092 26.2345 39.2345C24.6092 40.8598 23.6961 43.0642 23.6961 45.3628",
            "M40.4878 28.2461C41.2339 29.0803 41.6464 30.1603 41.6464 31.2794C41.6464 32.3986 41.2339 33.4786 40.4878 34.3128",
            "M43.8461 25.4294C45.2632 27.0488 46.0443 29.1276 46.0443 31.2794C46.0443 33.4313 45.2632 35.5101 43.8461 37.1294",
        ]
    }

    struct FaceToFaceButton: View {
        var showsRing = false

        var body: some View {
            Canvas { context, size in
                let s = size.width / 59.0977
                let c = CGPoint(x: 29.5 * s, y: 29.5 * s)
                let r = 29.5 * s
                let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                context.fill(circle, with: .color(LT.Color.pressed))
                if showsRing {
                    context.stroke(circle, with: .color(LT.Color.icon), style: StrokeStyle(lineWidth: 3.69361 * s))
                }
                let k: CGFloat = 0.76
                let a = k * s
                let tx = (29.5 - k * 33.40) * s
                let ty = (29.5 - k * 33.40) * s + 0.6 * s
                let transform = CGAffineTransform(scaleX: a, y: a).translatedBy(x: tx / a, y: ty / a)
                let style = StrokeStyle(lineWidth: 1.47744 * a, lineCap: .round, lineJoin: .round)
                for d in Self.icon {
                    context.stroke(SVGPath.parse(d).applying(transform), with: .color(LT.Color.icon), style: style)
                }
            }
            .aspectRatio(1, contentMode: .fit)
        }

        static let icon = [
            "M39.8966 43.1466C39.8966 40.8481 38.9835 38.6437 37.3582 37.0184C35.7329 35.393 33.5285 34.4799 31.2299 34.4799C28.9314 34.4799 26.727 35.393 25.1017 37.0184C23.4764 38.6437 22.5633 40.8481 22.5633 43.1466",
            "M36.6466 29.0633C36.6466 32.0548 34.2215 34.4799 31.2299 34.4799C28.2384 34.4799 25.8133 32.0548 25.8133 29.0633C25.8133 26.0717 28.2384 23.6466 31.2299 23.6466C34.2215 23.6466 36.6466 26.0717 36.6466 29.0633Z",
            "M44.2299 42.0633C44.2299 38.4124 42.0633 35.0216 39.8966 33.3966C40.6088 32.8623 41.1783 32.1606 41.5547 31.3537C41.9311 30.5469 42.1028 29.6596 42.0546 28.7706C42.0064 27.8815 41.7398 27.018 41.2784 26.2566C40.8169 25.4951 40.1749 24.8591 39.4091 24.4049",
        ]
    }

    static var logo: some View {
        Fill(draws: logoPaths, viewBox: CGSize(width: 40.46, height: 35.7), color: LT.Color.accent)
    }

    static let logoPaths: [String] = [
        "M12.686 1.79242C12.686 2.78235 11.8969 3.58485 10.9236 3.58485C9.95025 3.58485 9.1612 2.78235 9.1612 1.79242C9.1612 0.802496 9.95025 0 10.9236 0C11.8969 0 12.686 0.802496 12.686 1.79242Z",
        "M18.737 1.79242C18.737 2.78235 17.948 3.58485 16.9746 3.58485C16.0013 3.58485 15.2122 2.78235 15.2122 1.79242C15.2122 0.802496 16.0013 0 16.9746 0C17.948 0 18.737 0.802496 18.737 1.79242Z",
        "M24.7878 1.79242C24.7878 2.78235 23.9987 3.58485 23.0254 3.58485C22.052 3.58485 21.263 2.78235 21.263 1.79242C21.263 0.802496 22.052 0 23.0254 0C23.9987 0 24.7878 0.802496 24.7878 1.79242Z",
        "M30.8388 1.79242C30.8388 2.78235 30.0497 3.58485 29.0764 3.58485C28.1031 3.58485 27.314 2.78235 27.314 1.79242C27.314 0.802496 28.1031 0 29.0764 0C30.0497 0 30.8388 0.802496 30.8388 1.79242Z",
        "M9.6606 7.10997C9.6606 8.09989 8.87156 8.90239 7.89822 8.90239C6.92488 8.90239 6.13583 8.09989 6.13583 7.10997C6.13583 6.12004 6.92488 5.31754 7.89822 5.31754C8.87156 5.31754 9.6606 6.12004 9.6606 7.10997Z",
        "M15.7116 7.10997C15.7116 8.09989 14.9226 8.90239 13.9493 8.90239C12.9759 8.90239 12.1869 8.09989 12.1869 7.10997C12.1869 6.12004 12.9759 5.31754 13.9493 5.31754C14.9226 5.31754 15.7116 6.12004 15.7116 7.10997Z",
        "M21.7624 7.10997C21.7624 8.09989 20.9733 8.90239 20 8.90239C19.0267 8.90239 18.2376 8.09989 18.2376 7.10997C18.2376 6.12004 19.0267 5.31754 20 5.31754C20.9733 5.31754 21.7624 6.12004 21.7624 7.10997Z",
        "M27.8131 7.10997C27.8131 8.09989 27.0241 8.90239 26.0507 8.90239C25.0774 8.90239 24.2884 8.09989 24.2884 7.10997C24.2884 6.12004 25.0774 5.31754 26.0507 5.31754C27.0241 5.31754 27.8131 6.12004 27.8131 7.10997Z",
        "M33.8642 7.10997C33.8642 8.09989 33.0751 8.90239 32.1018 8.90239C31.1284 8.90239 30.3394 8.09989 30.3394 7.10997C30.3394 6.12004 31.1284 5.31754 32.1018 5.31754C33.0751 5.31754 33.8642 6.12004 33.8642 7.10997Z",
        "M6.63523 12.4275C6.63523 13.4174 5.84618 14.2199 4.87284 14.2199C3.8995 14.2199 3.11046 13.4174 3.11046 12.4275C3.11046 11.4375 3.8995 10.635 4.87284 10.635C5.84618 10.635 6.63523 11.4375 6.63523 12.4275Z",
        "M12.686 12.4275C12.686 13.4174 11.8969 14.2199 10.9236 14.2199C9.95025 14.2199 9.1612 13.4174 9.1612 12.4275C9.1612 11.4375 9.95025 10.635 10.9236 10.635C11.8969 10.635 12.686 11.4375 12.686 12.4275Z",
        "M18.737 12.4275C18.737 13.4174 17.948 14.2199 16.9746 14.2199C16.0013 14.2199 15.2122 13.4174 15.2122 12.4275C15.2122 11.4375 16.0013 10.635 16.9746 10.635C17.948 10.635 18.737 11.4375 18.737 12.4275Z",
        "M24.7878 12.4275C24.7878 13.4174 23.9987 14.2199 23.0254 14.2199C22.052 14.2199 21.263 13.4174 21.263 12.4275C21.263 11.4375 22.052 10.635 23.0254 10.635C23.9987 10.635 24.7878 11.4375 24.7878 12.4275Z",
        "M30.8388 12.4275C30.8388 13.4174 30.0497 14.2199 29.0764 14.2199C28.1031 14.2199 27.314 13.4174 27.314 12.4275C27.314 11.4375 28.1031 10.635 29.0764 10.635C30.0497 10.635 30.8388 11.4375 30.8388 12.4275Z",
        "M36.8895 12.4275C36.8895 13.4174 36.1005 14.2199 35.1272 14.2199C34.1538 14.2199 33.3648 13.4174 33.3648 12.4275C33.3648 11.4375 34.1538 10.635 35.1272 10.635C36.1005 10.635 36.8895 11.4375 36.8895 12.4275Z",
        "M3.60986 17.745C3.60986 18.7349 2.82081 19.5374 1.84747 19.5374C0.874131 19.5374 0.085083 18.7349 0.085083 17.745C0.085083 16.7551 0.874131 15.9526 1.84747 15.9526C2.82081 15.9526 3.60986 16.7551 3.60986 17.745Z",
        "M9.6606 17.745C9.6606 18.7349 8.87156 19.5374 7.89822 19.5374C6.92488 19.5374 6.13583 18.7349 6.13583 17.745C6.13583 16.7551 6.92488 15.9526 7.89822 15.9526C8.87156 15.9526 9.6606 16.7551 9.6606 17.745Z",
        "M15.7116 17.745C15.7116 18.7349 14.9226 19.5374 13.9493 19.5374C12.9759 19.5374 12.1869 18.7349 12.1869 17.745C12.1869 16.7551 12.9759 15.9526 13.9493 15.9526C14.9226 15.9526 15.7116 16.7551 15.7116 17.745Z",
        "M21.7624 17.745C21.7624 18.7349 20.9733 19.5374 20 19.5374C19.0267 19.5374 18.2376 18.7349 18.2376 17.745C18.2376 16.7551 19.0267 15.9526 20 15.9526C20.9733 15.9526 21.7624 16.7551 21.7624 17.745Z",
        "M27.8131 17.745C27.8131 18.7349 27.0241 19.5374 26.0507 19.5374C25.0774 19.5374 24.2884 18.7349 24.2884 17.745C24.2884 16.7551 25.0774 15.9526 26.0507 15.9526C27.0241 15.9526 27.8131 16.7551 27.8131 17.745Z",
        "M33.8642 17.745C33.8642 18.7349 33.0751 19.5374 32.1018 19.5374C31.1284 19.5374 30.3394 18.7349 30.3394 17.745C30.3394 16.7551 31.1284 15.9526 32.1018 15.9526C33.0751 15.9526 33.8642 16.7551 33.8642 17.745Z",
        "M39.9149 17.745C39.9149 18.7349 39.1259 19.5374 38.1525 19.5374C37.1792 19.5374 36.3901 18.7349 36.3901 17.745C36.3901 16.7551 37.1792 15.9526 38.1525 15.9526C39.1259 15.9526 39.9149 16.7551 39.9149 17.745Z",
        "M6.63523 23.0625C6.63523 24.0524 5.84618 24.8549 4.87284 24.8549C3.8995 24.8549 3.11046 24.0524 3.11046 23.0625C3.11046 22.0726 3.8995 21.2701 4.87284 21.2701C5.84618 21.2701 6.63523 22.0726 6.63523 23.0625Z",
        "M12.686 23.0625C12.686 24.0524 11.8969 24.8549 10.9236 24.8549C9.95025 24.8549 9.1612 24.0524 9.1612 23.0625C9.1612 22.0726 9.95025 21.2701 10.9236 21.2701C11.8969 21.2701 12.686 22.0726 12.686 23.0625Z",
        "M18.737 23.0625C18.737 24.0524 17.948 24.8549 16.9746 24.8549C16.0013 24.8549 15.2122 24.0524 15.2122 23.0625C15.2122 22.0726 16.0013 21.2701 16.9746 21.2701C17.948 21.2701 18.737 22.0726 18.737 23.0625Z",
        "M24.7878 23.0625C24.7878 24.0524 23.9987 24.8549 23.0254 24.8549C22.052 24.8549 21.263 24.0524 21.263 23.0625C21.263 22.0726 22.052 21.2701 23.0254 21.2701C23.9987 21.2701 24.7878 22.0726 24.7878 23.0625Z",
        "M30.8388 23.0625C30.8388 24.0524 30.0497 24.8549 29.0764 24.8549C28.1031 24.8549 27.314 24.0524 27.314 23.0625C27.314 22.0726 28.1031 21.2701 29.0764 21.2701C30.0497 21.2701 30.8388 22.0726 30.8388 23.0625Z",
        "M36.8895 23.0625C36.8895 24.0524 36.1005 24.8549 35.1272 24.8549C34.1538 24.8549 33.3648 24.0524 33.3648 23.0625C33.3648 22.0726 34.1538 21.2701 35.1272 21.2701C36.1005 21.2701 36.8895 22.0726 36.8895 23.0625Z",
        "M9.6606 28.3801C9.6606 29.37 8.87156 30.1725 7.89822 30.1725C6.92488 30.1725 6.13583 29.37 6.13583 28.3801C6.13583 27.3901 6.92488 26.5876 7.89822 26.5876C8.87156 26.5876 9.6606 27.3901 9.6606 28.3801Z",
        "M15.7116 28.3801C15.7116 29.37 14.9226 30.1725 13.9493 30.1725C12.9759 30.1725 12.1869 29.37 12.1869 28.3801C12.1869 27.3901 12.9759 26.5876 13.9493 26.5876C14.9226 26.5876 15.7116 27.3901 15.7116 28.3801Z",
        "M21.7624 28.3801C21.7624 29.37 20.9733 30.1725 20 30.1725C19.0267 30.1725 18.2376 29.37 18.2376 28.3801C18.2376 27.3901 19.0267 26.5876 20 26.5876C20.9733 26.5876 21.7624 27.3901 21.7624 28.3801Z",
        "M27.8131 28.3801C27.8131 29.37 27.0241 30.1725 26.0507 30.1725C25.0774 30.1725 24.2884 29.37 24.2884 28.3801C24.2884 27.3901 25.0774 26.5876 26.0507 26.5876C27.0241 26.5876 27.8131 27.3901 27.8131 28.3801Z",
        "M33.8642 28.3801C33.8642 29.37 33.0751 30.1725 32.1018 30.1725C31.1284 30.1725 30.3394 29.37 30.3394 28.3801C30.3394 27.3901 31.1284 26.5876 32.1018 26.5876C33.0751 26.5876 33.8642 27.3901 33.8642 28.3801Z",
        "M12.686 33.6976C12.686 34.6875 11.8969 35.49 10.9236 35.49C9.95025 35.49 9.1612 34.6875 9.1612 33.6976C9.1612 32.7077 9.95025 31.9052 10.9236 31.9052C11.8969 31.9052 12.686 32.7077 12.686 33.6976Z",
        "M18.737 33.6976C18.737 34.6875 17.948 35.49 16.9746 35.49C16.0013 35.49 15.2122 34.6875 15.2122 33.6976C15.2122 32.7077 16.0013 31.9052 16.9746 31.9052C17.948 31.9052 18.737 32.7077 18.737 33.6976Z",
        "M24.7878 33.6976C24.7878 34.6875 23.9987 35.49 23.0254 35.49C22.052 35.49 21.263 34.6875 21.263 33.6976C21.263 32.7077 22.052 31.9052 23.0254 31.9052C23.9987 31.9052 24.7878 32.7077 24.7878 33.6976Z",
        "M30.8388 33.6976C30.8388 34.6875 30.0497 35.49 29.0764 35.49C28.1031 35.49 27.314 34.6875 27.314 33.6976C27.314 32.7077 28.1031 31.9052 29.0764 31.9052C30.0497 31.9052 30.8388 32.7077 30.8388 33.6976Z",
    ]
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
            case "Z":
                path.closeSubpath()
            default:
                break
            }
        }
        return path
    }
}
