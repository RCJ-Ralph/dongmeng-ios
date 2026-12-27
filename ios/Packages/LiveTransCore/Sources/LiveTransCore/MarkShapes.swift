import Foundation

/// 登录页标志的一个点，或者一根横条（393 画板坐标）。
public struct MarkPiece: Equatable, Sendable {
    /// 中心 x、中心 y、宽、高、红、绿、蓝（0–255）、透明度。
    public var values: SIMD8<Double>

    public var x: Double { values[0] }
    public var y: Double { values[1] }
    public var width: Double { values[2] }
    public var height: Double { values[3] }
    public var red: Double { values[4] }
    public var green: Double { values[5] }
    public var blue: Double { values[6] }
    public var opacity: Double { values[7] }
}

/// 登录页正中的标志：37 个点来回变的五种样子（画板「登录页」，2026-12-27 Ralph 定）。坐标以标志正中为原点，没放大。
enum MarkShapes {
    /// 六边形慢慢呼吸、三圈点反着转、听到声音的圆、横条拼的圆、横条拼的六边形。
    enum Kind: Int, CaseIterable {
        case wait, spin, sound, speaker, bars
        var isBars: Bool { self == .speaker || self == .bars }
    }

    struct Dot {
        let x, y: Double
        /// 第几圈，正中是 0。
        let ring: Int
        let angle: Double
        /// 转圈时这一圈一共转过多少。
        let turn: Double
        var n: Double { Double(ring) }
    }

    struct Bar {
        /// 在圆里的高度和长短。
        let y, width: Double
        /// 左半边 -1，右半边 1。
        let side: Double
        /// 在六边形里的高度和长短。
        let hexY, hexWidth: Double
    }

    static let pitch = 20.0
    static let gray = SIMD3<Double>(195, 194, 183)
    static let orange = SIMD3<Double>(249, 128, 79)
    static let white = SIMD3<Double>(240, 239, 233)
    /// 转圈转多久对齐。
    static let spinTime = 1.9

    /// 正中一个，外面三圈。
    static let dots: [Dot] = {
        let turns = [0.0, 6, -5, 3]
        func corner(_ i: Int) -> (Double, Double) { (cos(Double(i) * .pi / 3), sin(Double(i) * .pi / 3)) }
        var dots: [Dot] = []
        for ring in 0...3 {
            for j in 0..<max(1, 6 * ring) {
                let side = ring > 0 ? j / ring : 0
                let share = ring > 0 ? Double(j % ring) / Double(ring) : 0
                let a = corner(side), b = corner(side + 1), r = Double(ring) * pitch
                dots.append(Dot(x: (a.0 + (b.0 - a.0) * share) * r, y: (a.1 + (b.1 - a.1) * share) * r, ring: ring,
                                angle: ring > 0 ? Double(j) / Double(6 * ring) * 2 * .pi : 0, turn: turns[ring] * .pi / 3))
            }
        }
        return dots
    }()

    /// 18 行，左右各一根；多出来的一个点和中间那根叠在一起。
    private static let bars: [Bar] = {
        var bars: [Bar] = []
        for i in 0..<18 {
            let row = Double(i) - 8.5, y = row * 7.5, hexY = row * 6.75
            for side in [-1.0, 1] {
                bars.append(Bar(y: y, width: (68 * 68 - y * y).squareRoot() - 3.5, side: side,
                                hexY: hexY, hexWidth: 70 - abs(hexY) / 3.0.squareRoot() - 3.5))
            }
        }
        bars.append(bars[17])
        return bars
    }()

    /// 点和横条就近配对。从圆变来用一套，变回六边形用另一套，静止时看不出换过。
    private static func paired(_ spots: [(Double, Double)], hex: Bool) -> [Bar] {
        var bars = Self.bars
        func cost(_ i: Int, _ bar: Bar) -> Double {
            let dx = spots[i].0 - bar.side * (3.5 + (hex ? bar.hexWidth : bar.width) / 2)
            let dy = spots[i].1 - (hex ? bar.hexY : bar.y)
            return dx * dx + dy * dy
        }
        var changed = true
        while changed {
            changed = false
            for i in 0..<bars.count {
                for j in 0..<i where cost(i, bars[j]) + cost(j, bars[i]) < cost(i, bars[i]) + cost(j, bars[j]) - 1e-6 {
                    bars.swapAt(i, j)
                    changed = true
                }
            }
        }
        return bars
    }

    private static let barsIn = paired(dots.map { (cos($0.angle + $0.turn) * $0.n * pitch, sin($0.angle + $0.turn) * $0.n * pitch) }, hex: false)
    private static let barsOut = paired(dots.map { ($0.x, $0.y) }, hex: true)

    /// 第 `index` 个点在某种样子里的位置、大小、颜色。`age`：换成这种样子多久了；`clock`：一直往前走的时间；
    /// `level`：声音多大；`push`：刚打出来的字推了多少。
    static func look(_ kind: Kind, index: Int, age z: Double, clock t: Double, level: Double, push: Double, period: Double) -> SIMD8<Double> {
        let dot = dots[index], n = dot.n
        switch kind {
        case .wait:
            let wave = sin(t * 1.9 - n * 0.55), near = push * (1 - n * 0.2)
            let size = 12 + 0.7 * wave + 1.3 * near
            return piece(dot.x, dot.y, size, size, gray, 0.62 + 0.12 * wave + 0.24 * near)
        case .spin:
            let u = unit(z / spinTime)
            let angle = dot.angle + dot.turn * (0.3 * u + 0.7 * smooth(u))
            let settled = smooth((z - spinTime + 0.24) / 0.24)
            let comet = trail(dot)
            let flash = max(0, 1 - abs(z - spinTime - 0.12) / 0.26)
            let hexX = dot.x * cos(dot.turn) - dot.y * sin(dot.turn), hexY = dot.x * sin(dot.turn) + dot.y * cos(dot.turn)
            let size = (11.2 + 0.8 * settled) * (1 + 0.3 * flash)
            let faint = dot.ring > 0 ? 0.16 + 0.84 * comet * comet : 0.3
            let r = n * pitch * 0.95 * (1 - settled)
            let color = gray + (SIMD3(repeating: 255) - gray) * flash
            return piece(cos(angle) * r + hexX * settled, sin(angle) * r + hexY * settled, size, size, color,
                         faint + (0.74 - faint) * settled + 0.26 * flash)
        case .sound:
            let wave = sin(t * 9 - n * 1.25)
            let r = n * pitch * (1.02 + 0.05 * level * wave)
            let size = 12.4 + 5.6 * level * wave * (1 - n * 0.1) + 1.6 * level
            return piece(cos(dot.angle + dot.turn) * r, sin(dot.angle + dot.turn) * r, size, size, gray, 0.9)
        case .speaker, .bars:
            let hex = kind == .bars
            let bar = (hex && z >= period ? barsOut : barsIn)[index]
            let y = hex ? bar.hexY : bar.y
            let width = (hex ? bar.hexWidth : bar.width) * (1 - 0.16 * level * (0.5 + 0.5 * sin(t * 8 - abs(y) * 0.09)))
            return piece(bar.side * (3.5 + width / 2), y, width, 3.4, white, 1)
        }
    }

    /// 转圈时像彗星一样，头亮尾暗；隔一圈反着来。
    static func trail(_ dot: Dot) -> Double {
        let way = dot.ring % 2 == 1 ? 1.0 : -1
        let share = (way * dot.angle / (2 * .pi)).truncatingRemainder(dividingBy: 1) + 1
        return share.truncatingRemainder(dividingBy: 1)
    }

    static func piece(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: SIMD3<Double>, _ opacity: Double) -> SIMD8<Double> {
        SIMD8(x, y, width, height, color.x, color.y, color.z, opacity)
    }

    static func unit(_ value: Double) -> Double { max(0, min(1, value)) }
    static func smooth(_ value: Double) -> Double { let u = unit(value); return u * u * (3 - 2 * u) }

    /// 弹簧从 0 弹到 1：`period` 一个来回多久，`damping` 小于 1，越小晃得越多。
    static func spring(_ time: Double, _ period: Double, _ damping: Double) -> Double {
        guard time > 0 else { return 0 }
        let w = 2 * Double.pi / period, d = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * time) * (cos(d * time) + damping * w / d * sin(d * time))
    }

    /// 马上起来、慢慢落下的一小下，`peak` 秒时最高，是 1。
    static func pulse(_ time: Double, _ peak: Double) -> Double {
        guard time > 0 else { return 0 }
        return time / peak * exp(1 - time / peak)
    }
}
