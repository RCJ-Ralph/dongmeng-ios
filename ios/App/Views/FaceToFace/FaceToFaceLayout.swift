import CoreGraphics

/// 主界面的两种模式。左键单向播报（语言转盘），右键面对面（平直底栏）。
enum MainMode: Equatable {
    case broadcast, faceToFace
}

/// 面对面模式的 393 画板坐标（FIGMA-SPEC §10）。
///
/// - 空闲态取自 393 画板 `466:32400`，直接用。
/// - 选语言态只有 532 稿 `21:15492`，已经按 `x × 0.738722`、`y × 0.738722 − 4.626` 换过一次。
///
/// 这些数只再乘 `屏幕宽 / 393`，不要再乘 393/532。
enum FaceToFaceLayout {
    static let pageWidth: CGFloat = 393
    static let pageHeight: CGFloat = 852

    /// 问候语整行中心。单向模式是 319，面对面的底栏矮，问候语往下 100。
    static let greetingCenterY: CGFloat = 419

    // MARK: 底栏 552:33844

    static let barTop: CGFloat = 701
    static let barHeight: CGFloat = 151.438

    // MARK: 两侧语言代码

    /// 空闲：左胶囊左缘 24.38，右胶囊右缘 366.78（右 26.22），高 20.98，中心 y 735.50。
    static let codeLeading: CGFloat = 24.38
    static let codeTrailing: CGFloat = 366.78
    static let codeHeight: CGFloat = 20.979
    static let codeCenterY: CGFloat = 735.50
    /// 选语言：左缘 24.38，右缘 370.10（532 右 31），高 23.64，中心 y 735.58，描边 1.477。
    static let codeOpenTrailing: CGFloat = 370.10
    static let codeOpenHeight: CGFloat = 23.64
    static let codeOpenCenterY: CGFloat = 735.58
    static let codeBorder: CGFloat = 1.477
    static let codePadding: CGFloat = 8.865
    static let codeSize: CGFloat = 12.558
    /// App 打包的 Sora 和 Figma 用的字形宽度、字距略有不同，同字号墨迹宽约 3.4%。
    /// 改字号不是等比的（12.14 时 CHN 反而窄 1.33），所以字号保持 12.558，只在显示上缩 0.967：
    /// 左边以左缘为准，右边以中心为准（3× 实测：CHN 34.0–64.33 → 34.0–63.33，USA 中心 343.5 对 343.33）。
    static let codeInkScale: CGFloat = 0.967
    /// 选中胶囊在远离基准的一侧收进 0.67（3× 实测：USA 胶囊左缘 320.0 对 Figma 320.67）。点按区域不变。
    static let codePillTrim: CGFloat = 0.67
    static let codeTracking: CGFloat = 0.1477
    /// 532 热区 71×44 / 67×44，换成 52.45×32.50。胶囊外各补到这个大小。
    static let codeHitHeight: CGFloat = 32.50

    // MARK: 字母条 163:31240（空闲）/ 字母条（选语言）

    /// 字母间距 29.372（532 的 39.76）。空闲时选中芯片在 (197.00, 735.67)。
    static let letterPitch: CGFloat = 29.372
    /// 空闲：字形中心 y 735.95（Sora Bold 11 的行框顶在 729.02）。
    /// 其余字母按 196.70 + n × 29.372 排，Figma 各字形中心离这条线都在 0.33pt 以内。
    static let letterX: CGFloat = 196.70
    static let letterY: CGFloat = 735.95
    static let chip = CGPoint(x: 197.00, y: 735.67)
    static let letterSize: CGFloat = 11
    /// 选语言：字母和芯片都以 (196.50, 735.57) 为中心，字号 10.342，颜色 #B6B5AB。
    static let openLetterX: CGFloat = 196.50
    static let openLetterY: CGFloat = 735.57
    static let openLetterSize: CGFloat = 10.342
    static let chipSize: CGFloat = 20.684
    static let letterHit: CGFloat = 29.549
    static let openLetterHitHeight: CGFloat = 41.368

    // MARK: 刻度尺 114:5414（只在选语言时出现）

    /// 叠加层顶 650.62，名称视窗高 45.80。
    static let rulerTop: CGFloat = 650.62
    static let nameWindowHeight: CGFloat = 45.80
    /// 名称胶囊：中心 y 668.35，高 23.64，左右留白 9.603，相邻胶囊间隔 2.364。
    static let nameCenterY: CGFloat = 668.35
    static let nameHeight: CGFloat = 23.64
    static let namePadding: CGFloat = 9.603
    static let nameGap: CGFloat = 2.364
    static let nameSize: CGFloat = 12.558
    static let nameTracking: CGFloat = 0.1477
    /// 名称条拖过两头最多再拖出多少（设计稿演示 532 帧里 30，乘 0.738722）。
    static let nameOverscroll: CGFloat = 22.16
    /// 刻度带：y 689.04–696.42，周期 4.2719，每根宽 1.9149，`#4A4946`，以 x = 0 为第一根中心。
    static let tickTop: CGFloat = 689.04
    static let tickBottom: CGFloat = 696.42
    static let tickPitch: CGFloat = 4.27186
    static let tickWidth: CGFloat = 1.9149
    static let tickCount = 93
    /// 单端指针（60:17846），532 组件放在 (258, 895)。
    static let pointerOrigin = CGPoint(x: 258, y: 895)

    // MARK: 按键

    static let record = CGPoint(x: 49.49, y: 798.88)
    static let archive = CGPoint(x: 343.51, y: 798.88)
    static let keyDiameter: CGFloat = 65.008
    static let slot = CGPoint(x: 196.26, y: 798.88)
    static let slotWidth: CGFloat = 169.906
    static let slotHeight: CGFloat = 66.485
    /// 按键槽里的两个模式键。导出图：单向 59.0977 无环；面对面 63.4323 带环。
    static let broadcast = CGPoint(x: 143.08, y: 798.64)
    static let faceToFace = CGPoint(x: 251.02, y: 798.64)
    static let broadcastArt: CGFloat = 59.0977
    static let faceArt: CGFloat = 63.4323

    // MARK: 对话中的面板（2026-12-25 Ralph 定）

    /// 对话中底栏收成一条，给字幕让地方；点录音键和话筒以外的任何地方，弹成完整转盘。
    /// 一条和转盘是同一个画面连续变形，见 `PanelFace`、`PanelBend`。
    /// 展开后语言名胶囊顶在 551.6，字幕到这里为止。
    static let panelTop: CGFloat = 540
    /// 收起时，点左边这么宽改我方语言，其余改对方语言。
    static let panelSourceWidth: CGFloat = 110
    /// 展开后这么多秒没人碰就缩回去。
    static let panelIdle: Double = 4

    // MARK: 说话键（2026-12-25 Ralph 定，画板「右上角 = 对方，文件夹 = 我方」）

    /// 右上角的切换视图键在对话中伸长成这么宽，整枚是对方话筒；高仍是 44。和顶栏一样不随屏幕缩放。
    static let farMicWidth: CGFloat = 96
    /// 顶栏正中的对话时长，字号 15。
    static let clockSize: CGFloat = 15

    /// 532 → 393，只换一次。
    static func from532(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * 0.738722, y: y * 0.738722 - 4.626)
    }
}
