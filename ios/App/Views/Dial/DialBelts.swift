import SwiftUI
import UIKit
import LiveTransCore

/// 转盘上的语言名和字母。选中的圆牌是固定的取景框：名字、字母连续地从里面滑过去，
/// 框里那一段是深色的，框外是灰色的；圆牌宽度在相邻两种语言之间过渡（2026-12-25 Ralph 定）。
/// 以前圆牌只显示最近的一种，拖到一半会盖住旁边的名字。
///
/// 单向转盘和面对面的面板都用这里的：`bend` 是 1 时和转盘的圆弧重合。自己不插值，外层是 `Animatable`。
enum DialLens {
    /// 离正中不到半格时，字从沿弧转成和框里一样的直排。
    static func flatness(_ distance: CGFloat) -> CGFloat {
        let x = max(0, 1 - 2 * abs(distance))
        return x * x * (3 - 2 * x)
    }
}

struct NameBelt: View {
    let bend: PanelBend
    /// 停在哪种语言（小数下标，可以超出一圈）。
    let position: CGFloat
    let unit: CGFloat
    let enabledLanguages: Set<String>
    let onSelect: (DialLanguage) -> Void
    /// 点圆牌。面板里点它没有动作。
    var onPill: (() -> Void)?
    /// 旁白在圆牌上上下划：换成后一种（1）、前一种（-1）。
    var onNudge: ((Int) -> Void)?

    private typealias D = DialLayout
    private typealias Track = LanguageDial.NameTrack

    static let pillHeight: CGFloat = 22.97
    static let pillPadding: CGFloat = 8.19
    /// 圆牌中心多高。
    static func pillY(_ bend: PanelBend) -> CGFloat { bend.top - bend.mix(13, 29.7) + 0.13 }

    private var board: CGSize { CGSize(width: D.pageWidth * unit, height: D.pageHeight * unit) }
    private var apex: CGPoint { CGPoint(x: D.nameCenter.x, y: bend.top - bend.mix(13, 29.7)) }
    private var pillCenter: CGPoint { CGPoint(x: D.namePill.x, y: Self.pillY(bend)) }

    private struct Placed {
        let point: CGPoint
        let degrees: CGFloat
    }

    /// 名字里离选中点 `arc` 远的一个字放在哪。
    private func place(_ arc: CGFloat, curvature: CGFloat, flatness: CGFloat) -> Placed {
        let spot = PanelBend.spot(apex: apex, curvature: curvature, arc: arc)
        return Placed(point: CGPoint(x: spot.point.x + (pillCenter.x + arc - spot.point.x) * flatness,
                                     y: spot.point.y + (pillCenter.y - spot.point.y) * flatness),
                      degrees: spot.degrees * (1 - flatness))
    }

    var body: some View {
        let here = Track.degrees(at: position)
        let nearest = Int(position.rounded())
        let curvature = bend.curvature(outward: 28.3)
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            ForEach(Array((nearest - 6)...(nearest + 6)), id: \.self) { index in
                let angle = Track.degrees(at: CGFloat(index)) - here
                let visibility = LanguageDial.nameVisibility(angle)
                let distance = CGFloat(index) - position
                // 正好停在正中的那个整个在圆牌里，不用再画灰的。
                if visibility > 0, abs(distance) > 0.008 {
                    name(DialLanguage.at(index), arc: angle * Track.arcPerDegree, distance: distance,
                         curvature: curvature, visibility: visibility)
                }
            }
            pill(here: here, curvature: curvature)
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    /// 一个语言名：逐字沿弧摆（设计稿的 textPath），整行中点在 `arc`。
    /// 字本身不接点击；另放一块沿切线的透明条接点按和读屏。
    @ViewBuilder
    private func name(_ language: DialLanguage, arc: CGFloat, distance: CGFloat, curvature: CGFloat,
                      visibility: Double) -> some View {
        // 没开通：只换成 text/disabled（#4A4946），字号、位置不变。
        let usable = language.isEnabled(in: enabledLanguages)
        let label = Track.label(language)
        let flatness = DialLens.flatness(distance)
        ForEach(Array(label.glyphs.enumerated()), id: \.offset) { item in
            let spot = place(arc + item.element.offset, curvature: curvature, flatness: flatness)
            glyph(item.element.text, of: language, color: usable ? LT.Color.secondary : LT.Color.disabled)
                .rotationEffect(.degrees(Double(spot.degrees)))
                .position(x: spot.point.x * unit, y: spot.point.y * unit)
                .opacity(visibility)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        if visibility > 0.5, abs(distance) > 0.5 {
            let middle = place(arc, curvature: curvature, flatness: flatness)
            DialSpot(center: CGPoint(x: middle.point.x * unit, y: middle.point.y * unit), board: board) {
                Color.clear
                    .frame(width: label.length * unit, height: 22 * unit)
                    .contentShape(Rectangle())
                    .rotationEffect(.degrees(Double(middle.degrees)))
                    .onTapGesture { onSelect(language) }
                    .accessibilityElement()
                    .accessibilityLabel(language.displayName)
                    .accessibilityValue(usable ? "" : "未开通")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func glyph(_ text: String, of language: DialLanguage, color: Color) -> some View {
        Text(text)
            .font(LTFont.hanFixed(LanguageDial.nameSize * unit, .bold))
            .foregroundStyle(color)
            .fixedSize()
            // 黑体在这个字号上会偏大一档，收到 0.975 后墨迹框落进画板 0.5pt。
            .scaleEffect(LanguageDial.labelScale(language))
    }

    /// 高度和左右留白沿用英语胶囊；宽度跟着全文走，不截断。中心在指针正上方。
    private func pill(here: CGFloat, curvature: CGFloat) -> some View {
        let base = Int(floor(position))
        let fraction = position - floor(position)
        let from = Track.label(DialLanguage.at(base)).length
        let to = Track.label(DialLanguage.at(base + 1)).length
        let width = from + (to - from) * fraction + 2 * Self.pillPadding
        let selected = DialLanguage.at(Int(position.rounded()))
        return DialSpot(center: CGPoint(x: pillCenter.x * unit, y: pillCenter.y * unit), board: board) {
            ZStack {
                Capsule().fill(LT.Color.icon)
                ForEach([base, base + 1], id: \.self) { index in
                    let distance = CGFloat(index) - position
                    if abs(distance) < 0.999 {
                        let language = DialLanguage.at(index)
                        let arc = (Track.degrees(at: CGFloat(index)) - here) * Track.arcPerDegree
                        let flatness = DialLens.flatness(distance)
                        ForEach(Array(Track.label(language).glyphs.enumerated()), id: \.offset) { item in
                            let spot = place(arc + item.element.offset, curvature: curvature, flatness: flatness)
                            glyph(item.element.text, of: language, color: LT.Color.onLight)
                                .rotationEffect(.degrees(Double(spot.degrees)))
                                .offset(x: (spot.point.x - pillCenter.x) * unit, y: (spot.point.y - pillCenter.y) * unit)
                        }
                    }
                }
            }
            .frame(width: width * unit, height: Self.pillHeight * unit)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .scaleEffect(bend.mix(0.8, 1))
            .modifier(PillGivesWay())
            .onTapGesture { onPill?() }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("dial.selectedLanguage")
            .accessibilityLabel(selected.displayName)
            .accessibilityAddTraits(.isSelected)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onNudge?(1)
                case .decrement: onNudge?(-1)
                @unknown default: break
                }
            }
        }
    }
}

/// 字母条：间距一直是一个字母，只是从直的弯成弧。不绕回：Y 旁边是 Z，Z 后面没有 A。
/// 外圈越过接缝时，旧的一排淡出，新的一排淡入（2026-12-29 Ralph）。
struct LetterBelt: View {
    let bend: PanelBend
    /// 字母条走到哪（0 = A，25 = Z，26 = 下一排的 A，拖过头时略超出），见 `LetterRows`。
    let letter: CGFloat
    /// 露着的是哪一排。
    let row: Int
    let unit: CGFloat
    /// 393 画板上的字号。
    let fontSize: CGFloat
    /// 控件标识的前缀：转盘是 `dial`，收成一条时是 `f2f`。
    let prefix: String
    let onLetter: (Int) -> Void

    private typealias D = DialLayout
    private typealias F = FaceToFaceLayout

    private var board: CGSize { CGSize(width: D.pageWidth * unit, height: D.pageHeight * unit) }
    private var apex: CGPoint {
        CGPoint(x: bend.mix(F.letterX, D.letterCenter.x), y: bend.mix(F.letterY, D.letterCenter.y - D.letterRadius))
    }
    private var chipCenter: CGPoint {
        CGPoint(x: bend.mix(F.chip.x, D.letterChip.x), y: bend.mix(F.chip.y, D.letterChip.y))
    }

    /// 换排时的淡出淡入。只管透明度，位置照样一帧一帧跟着走。
    private static let fade = Animation.easeInOut(duration: 0.2)

    private var rows: [Int] { LetterRows.pair(at: Double(letter), row: row) }
    private func place(in row: Int) -> CGFloat { CGFloat(LetterRows.place(of: Double(letter), in: row)) }

    private func spot(_ delta: CGFloat) -> PanelBend.Spot {
        PanelBend.spot(apex: apex, curvature: bend.progress / D.letterRadius,
                       arc: delta * bend.mix(F.letterPitch, D.letterRadius * D.letterStep * .pi / 180))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            ForEach(rows, id: \.self) { each in
                letters(in: each)
                    .animation(Self.fade) { $0.opacity(each == row ? 1 : 0) }
            }
            chip
        }
        .frame(width: board.width, height: board.height, alignment: .topLeading)
    }

    /// 一排字母。露着的那排能点；正在淡掉的、还没淡进来的只有样子，不接手指，旁白也不读。
    private func letters(in each: Int) -> some View {
        let box = F.letterHit * unit, letter = place(in: each)
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: board.width, height: board.height)
                .allowsHitTesting(false)
            ForEach(0..<26, id: \.self) { index in
                let delta = CGFloat(index) - letter
                let opacity = self.opacity(abs(delta))
                if abs(delta) > 0.01, opacity > 0.005 {
                    let spot = self.spot(delta)
                    let glyph = Self.glyph(index)
                    // 有一半已经滑进圆片的字母不接点按。
                    let isAside = abs(delta) > 0.45
                    let face = Text(glyph)
                        .font(LTFont.soraFixed(fontSize * unit, .bold))
                        .foregroundStyle(LT.Color.placeholder)
                        .opacity(opacity)
                        .frame(width: box, height: box)
                        .contentShape(Rectangle())
                    Group {
                        if each == row {
                            Button { onLetter(index) } label: { face }
                                .buttonStyle(.plain)
                                .allowsHitTesting(isAside)
                                .accessibilityHidden(!isAside)
                                .accessibilityIdentifier("\(prefix).letter.\(glyph)")
                                .accessibilityLabel(glyph)
                                .transition(.identity)
                        } else {
                            face
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                                .transition(.identity)
                        }
                    }
                    .rotationEffect(.degrees(Double(spot.degrees)))
                    .offset(x: spot.point.x * unit - box / 2, y: spot.point.y * unit - box / 2)
                }
            }
        }
    }

    private var chip: some View {
        let size = D.letterChipSize * unit
        let center = chipCenter
        // 收起时字比圆片低 0.28，展开后两个中心重合。
        let nudge = (F.letterY - F.chip.y) * (1 - min(1, bend.progress))
        let selected = Self.glyph(Int(place(in: row).rounded()))
        return ZStack {
            Circle().fill(LT.Color.icon)
            ForEach(rows, id: \.self) { each in
                let letter = place(in: each), base = Int(floor(letter))
                ZStack {
                    ForEach([base, base + 1], id: \.self) { index in
                        let delta = CGFloat(index) - letter
                        if (0..<26).contains(index), abs(delta) < 0.999 {
                            let spot = self.spot(delta)
                            let flatness = DialLens.flatness(delta)
                            Text(Self.glyph(index))
                                .font(LTFont.soraFixed(fontSize * unit, .bold))
                                .foregroundStyle(LT.Color.onLight)
                                .fixedSize()
                                .rotationEffect(.degrees(Double(spot.degrees * (1 - flatness))))
                                .offset(x: (spot.point.x - center.x) * (1 - flatness) * unit,
                                        y: ((spot.point.y - center.y) * (1 - flatness) + nudge * flatness) * unit)
                        }
                    }
                }
                .animation(Self.fade) { $0.opacity(each == row ? 1 : 0) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .offset(x: center.x * unit - size / 2, y: center.y * unit - size / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("\(prefix).selectedLetter")
        .accessibilityLabel(selected)
        .accessibilityAddTraits(.isSelected)
    }

    /// 最外一档（±4）只有转盘上有，V 旁边才能点到 Z；跟着展开慢慢出来。
    private func opacity(_ distance: CGFloat) -> Double {
        if distance < 1.5 { return 0.75 }
        if distance < 2.5 { return 0.45 }
        if distance < 3.5 { return 0.15 }
        if distance <= 4.15 { return 0.15 * Double(min(1, bend.progress)) }
        return 0
    }

    private static func glyph(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + min(25, max(0, index)))))
    }
}
