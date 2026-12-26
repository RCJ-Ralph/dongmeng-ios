import CoreGraphics

/// 主界面的两种模式。左键单向播报（语言转盘），右键面对面（一条底栏，点开是同样的转盘）。
enum MainMode: Equatable {
    case broadcast, faceToFace
}

/// 面对面模式的 393 画板坐标（FIGMA-SPEC §10）。
///
/// 取自 393 画板 `466:32400`，只再乘 `屏幕宽 / 393`，不要再乘 393/532。
enum FaceToFaceLayout {
    static let pageWidth: CGFloat = 393
    static let pageHeight: CGFloat = 852

    // MARK: 底栏 552:33844

    static let barTop: CGFloat = 701
    static let barHeight: CGFloat = 151.438

    // MARK: 两侧语言代码

    /// 左胶囊左缘 24.38，右胶囊右缘 366.78（右 26.22），中心 y 735.50。
    static let codeLeading: CGFloat = 24.38
    static let codeTrailing: CGFloat = 366.78
    static let codeCenterY: CGFloat = 735.50
    static let codePadding: CGFloat = 8.865
    static let codeSize: CGFloat = 12.558
    /// App 打包的 Sora 和 Figma 用的字形宽度、字距略有不同，同字号墨迹宽约 3.4%。
    /// 改字号不是等比的（12.14 时 CHN 反而窄 1.33），所以字号保持 12.558，只在显示上缩 0.967：
    /// 左边以左缘为准，右边以中心为准（3× 实测：CHN 34.0–64.33 → 34.0–63.33，USA 中心 343.5 对 343.33）。
    static let codeInkScale: CGFloat = 0.967
    static let codeTracking: CGFloat = 0.1477
    /// 代码往下让字号的这么多，大写字母在胶囊里上下正好居中（截图实测原来偏上 0.39）。
    static let codeDrop: CGFloat = 0.031
    /// 收成一条时的完整语言名：Noto Sans SC Medium 14。
    static let nameSize: CGFloat = 14

    // MARK: 字母条 163:31240

    /// 字母间距 29.372（532 的 39.76）。选中芯片在 (197.00, 735.67)。
    static let letterPitch: CGFloat = 29.372
    /// 字形中心 y 735.95（Sora Bold 11 的行框顶在 729.02）。
    /// 其余字母按 196.70 + n × 29.372 排，Figma 各字形中心离这条线都在 0.33pt 以内。
    static let letterX: CGFloat = 196.70
    static let letterY: CGFloat = 735.95
    static let chip = CGPoint(x: 197.00, y: 735.67)
    static let letterSize: CGFloat = 11
    static let letterHit: CGFloat = 29.549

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

    // MARK: 面板（2026-12-25 Ralph 定）

    /// 平时收成一条；点录音键、话筒、模式键以外的任何地方，弹成完整转盘。
    /// 一条和转盘是同一个画面连续变形，见 `PanelFace`、`PanelBend`。
    /// 展开后语言名胶囊顶在 551.6，字幕到这里为止。
    static let panelTop: CGFloat = 540
    /// 收起时，点左边这么宽改我方语言，其余改对方语言。
    static let panelSourceWidth: CGFloat = 110
    /// 展开后这么多秒没人碰就缩回去。
    static let panelIdle: Double = 4

    // MARK: 说话键（2026-12-25 Ralph 定，画板「我方状态胶囊 · 整屏效果」）

    /// 左上角整枚是对方话筒，这么宽；高仍是 44。和顶栏一样不随屏幕缩放。
    static let farMicWidth: CGFloat = 96
    /// 对方的锁在话筒右边，隔这么远。
    static let farLockGap: CGFloat = 8
    /// 锁还和话筒连着时，中间那段半高（画板「锁从话筒里分裂出来」，2026-12-26 Ralph 定）。
    static let nearLockNeck: CGFloat = 11
    static let farLockNeck: CGFloat = 9
    /// 顶栏正中的录音时长，字号 15。
    static let clockSize: CGFloat = 15
}
