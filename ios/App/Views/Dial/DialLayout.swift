import CoreGraphics
import SwiftUI

/// 393 画板的绝对坐标（SPEC.md）。这些数已经是 393 尺寸，只再乘 `屏幕宽 / 393`。
struct DialLayout {
    let width: CGFloat
    var open: Bool

    static let pageWidth: CGFloat = 393
    static let pageHeight: CGFloat = 852

    var unit: CGFloat { width / Self.pageWidth }
    func s(_ value: CGFloat) -> CGFloat { value * unit }
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: s(x), y: s(y)) }

    static let dialCenter = CGPoint(x: 196.50, y: 823.34)
    static let dialRadiusX: CGFloat = 230.48
    static let dialRadiusY: CGFloat = 230.34

    static let slotCenter = CGPoint(x: 197.00, y: 822.75)
    static let slotRadius: CGFloat = 131.86
    static let slotWidth: CGFloat = 76.088
    static let slotSweep: CGFloat = 39.80

    static let letterCenter = CGPoint(x: 196.48, y: 822.01)
    static let letterRadius: CGFloat = 197.61
    static let letterStep: CGFloat = 8.5
    static let letterChip = CGPoint(x: 197.00, y: 624.27)
    static let letterChipSize: CGFloat = 20.684

    static let tickCenter = CGPoint(x: 196.50, y: 822.0)
    static let tickRadius: CGFloat = 236.39
    static let tickLength: CGFloat = 7.39
    static let tickInner: CGFloat = tickRadius - tickLength / 2
    static let tickOuter: CGFloat = tickRadius + tickLength / 2
    static let tickWidth: CGFloat = 1.91
    static let tickPitch: CGFloat = 1.0345

    static let nameCenter = CGPoint(x: 196.50, y: 822.0)
    static let nameRadius: CGFloat = 258.7
    // 设计稿英语在 0° 时六个标签的角度是 −40.15、−25.26、−11.87、0、11.92、24.04；
    // 现在不按槽位摆，改成等空隙的带子（`LanguageDial.NameTrack`），空隙就是从这六个量出来的。
    static let namePill = CGPoint(x: 196.27, y: 563.43)
    static let namePillHeight: CGFloat = 23.64
    static let namePillWidth: CGFloat = 40.33

    static let chn = CGPoint(x: 46.70, y: 696.89)
    static let usa = CGPoint(x: 346.44, y: 697.06)
    static let usaPill = CGPoint(x: 347.9, y: 695.0)
    /// 编辑源语言时左边的胶囊。设计稿只画了右边选中（`usaPill`），这里按转盘中线镜像：
    /// 和 `chn` 的偏移与 `usaPill` 相对 `usa` 的偏移左右对称（x −1.46，y −2.06）。
    static let chnPill = CGPoint(x: 45.24, y: 694.83)
    static let codeRotation: CGFloat = 50

    static let swap = CGPoint(x: 197.74, y: 694.20)
    static let swapSize: CGFloat = 17.729

    static let broadcast = CGPoint(x: 111.55, y: 720.78)
    static let faceToFace = CGPoint(x: 281.45, y: 720.78)
    static let modeDiameter: CGFloat = 59.098
    static let modeRingRadius: CGFloat = 29.869
    static let modeRingWidth: CGFloat = 3.694
    static let broadcastArt: CGFloat = 63.4323
    static let faceArt: CGFloat = 59.0977

    static let leftNotch = CGPoint(x: 29.55, y: 832.72)
    static let rightNotch = CGPoint(x: 363.45, y: 832.72)
    static let notchRadius: CGFloat = 76.088

    static let record = CGPoint(x: 44.32, y: 800.58)
    static let archive = CGPoint(x: 348.68, y: 800.58)
    static let keyDiameter: CGFloat = 65.008
    static let dotRadius: CGFloat = 10.342
    static let dotStroke: CGFloat = 2.955

    static let pointerStemTop: CGFloat = 576.0
    static let pointerApex: CGFloat = 601.1
    static let pointerBase: CGFloat = 608.9
    static let pointerStemWidth: CGFloat = 1.477
    static let pointerBaseWidth: CGFloat = 11.82

    func polar(_ center: CGPoint, _ radius: CGFloat, _ degrees: CGFloat) -> CGPoint {
        let radians = degrees * .pi / 180
        return p(center.x + radius * sin(radians), center.y - radius * cos(radians))
    }
}
