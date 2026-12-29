import Foundation

/// 一种手感里的一段震动。数字照方案页的 haptics.json，时间是毫秒，都是中档。
enum Piece {
    /// 短促一下：什么时候、强度、锐度。
    case tap(Double, Double, Double)
    /// 连续震：什么时候、多长、开头强度、结尾强度、锐度。
    case hum(Double, Double, Double, Double, Double)
}

/// LiveTrans 里用的系统震动。「手机现在的」是 361d964；「下一版的」是正在测的 de2480f5，整体大一档。
enum Today {
    case none
    case soft, light, medium, rigid, warning
    /// 转盘：每过一格一下。
    case ticks
    /// 慢慢推进专注：长出来一下、推到位一下。
    case twoLights
    // 下一版的：软的 1、中的 0.9、重的 1、硬的 0.6。
    case softNext, lightNext, heavyNext, ticksNext, twoLightsNext

    /// 同一处在下一版里用哪种。
    var next: Today {
        switch self {
        case .soft: .softNext
        case .light: .lightNext
        case .medium: .heavyNext
        case .ticks: .ticksNext
        case .twoLights: .twoLightsNext
        default: self
        }
    }
}

enum DragKind { case lock, taut, dial, push }

struct Feel: Identifiable {
    let id, name, feel, place, say: String
    let pieces: [Piece]
    var today: Today = .none
    var todayNote = ""
    var drag: DragKind?
    var tip = ""

    static let all: [Feel] = [
        Feel(id: "key", name: "圆键", feel: "很脆的一小下", place: "专注、菜单、叉、＋",
             say: "手指一碰到就震，后面的动画不再震。",
             pieces: [.tap(0, 0.45, 0.6)], today: .soft, todayNote: "手机现在的、下一版的，都只有点专注会震"),
        Feel(id: "talk", name: "按住话筒", feel: "沉下去", place: "按下话筒",
             say: "闷而厚，带一点尾巴，像把一个有分量的键压到底。",
             pieces: [.tap(0, 0.8, 0.25), .hum(12, 45, 0.3, 0, 0.1)], today: .medium),
        Feel(id: "up", name: "松开话筒", feel: "弹起来", place: "松开话筒",
             say: "比按下轻、比按下脆，闭着眼也分得清是按还是松。",
             pieces: [.tap(0, 0.4, 0.8)], today: .light),
        Feel(id: "lock", name: "锁住话筒", feel: "滑到头，咔嗒扣上", place: "右滑锁住",
             say: "越靠近锁越紧，到位时前后两小下，像门锁扣上。",
             pieces: [.hum(0, 130, 0.05, 0.35, 0.2), .tap(140, 0.5, 0.5), .tap(185, 0.9, 0.75)],
             today: .rigid, drag: .lock, tip: "往右拖到头"),
        Feel(id: "line", name: "按住中线", feel: "被吸住", place: "面对面的中线",
             say: "先轻轻变强，像被拉过去，再嗒一下贴住。",
             pieces: [.hum(0, 65, 0.07, 0.45, 0.12), .tap(73, 0.8, 0.5)]),
        Feel(id: "taut", name: "中线拉过头", feel: "越拉越绷", place: "拉到两端还往外拉",
             say: "碰到头先一下，再往外拉，手里会越来越绷。松手不震。",
             pieces: [.tap(0, 0.5, 0.4), .hum(20, 320, 0.08, 0.5, 0.05)],
             drag: .taut, tip: "往右拖，过了刻度就是拉过头"),
        Feel(id: "dial", name: "语言转盘", feel: "细齿轮", place: "转盘和字母条",
             say: "过一种语言一小格，换字母时重一格。转得越快越轻，变成一串细密的滑动感。",
             pieces: [.tap(0, 0.35, 0.7), .tap(80, 0.35, 0.7), .tap(160, 0.35, 0.7), .tap(240, 0.65, 0.5), .tap(320, 0.35, 0.7)],
             today: .ticks, drag: .dial, tip: "慢慢拖，再快快拖"),
        Feel(id: "swap", name: "对调语言", feel: "一脆一闷", place: "两种语言换位",
             say: "两下挨得很近，前一下脆，后一下闷，像两块牌子换了位。",
             pieces: [.tap(0, 0.5, 0.85), .tap(75, 0.5, 0.25)], today: .light),
        Feel(id: "push", name: "推进专注", feel: "推开一道门", place: "按住＋往上推",
             say: "推的时候有阻力，过了那条线，一下松开。",
             pieces: [.hum(0, 240, 0.08, 0.45, 0.15), .tap(250, 0.9, 0.3)],
             today: .twoLights, drag: .push, tip: "往右推过那条线"),
        Feel(id: "fade", name: "30 秒没说话", feel: "慢慢泄掉", place: "锁住的话筒自己结束",
             say: "由强到无，不用看屏幕就知道它停了，不是你碰到了什么。",
             pieces: [.hum(0, 260, 0.45, 0, 0.1)], today: .light),
        Feel(id: "no", name: "现在用不了", feel: "闷闷两下", place: "按了用不了的话筒、出错",
             say: "低而钝，跟别的都不像。",
             pieces: [.tap(0, 0.65, 0.08), .tap(110, 0.65, 0.08)], today: .warning),
        Feel(id: "heart", name: "对方的译文到了", feel: "一下心跳", place: "新点子：对方说完，译文出来",
             say: "很轻的两下，像心跳。你可以一直看着对方，不用低头等屏幕。",
             pieces: [.tap(0, 0.4, 0.12), .tap(130, 0.25, 0.1)]),
    ]
}

enum Level: String, CaseIterable {
    case light = "轻", middle = "中", heavy = "重"
    var scale: Double { self == .light ? 0.7 : self == .middle ? 1 : 1.3 }
}
