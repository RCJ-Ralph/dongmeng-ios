/// 项目可选的 12 种颜色（2026-12-27 定稿「项目颜色」）：苹果的 12 种系统色。
///
/// 存下来、同步出去的仍是 0xRRGGBB，画的时候才换成系统颜色，所以苹果调了色也跟着变。
/// 以前的 12 种按色相对应过来，只换显示，存着的数值不改。
public enum ProjectColor: Int, CaseIterable, Sendable {
    case red = 0xFF4245, orange = 0xFF9230, yellow = 0xFFD600, green = 0x30D158, mint = 0x00DAC3, teal = 0x00D2E0
    case cyan = 0x3CD3FE, blue = 0x0091FF, indigo = 0x6D7CFF, purple = 0xDB34F2, pink = 0xFF375F, brown = 0xB78A66

    /// 2026-12-27 以前那一格的颜色（设计稿 project/01..12）。
    public var former: Int {
        switch self {
        case .red: 0xC77A6B
        case .orange: 0xD08A5E
        case .yellow: 0xBFB063
        case .green: 0x9AA86E
        case .mint: 0x86A57C
        case .teal: 0x6FA89A
        case .cyan: 0x7FA8B5
        case .blue: 0x7F95BA
        case .indigo: 0x8C86C0
        case .purple: 0xA88DB5
        case .pink: 0xC27E9C
        case .brown: 0xC99A5B
        }
    }

    /// 存着的颜色是哪一种，新旧数值都认。都不是（别的客户端自己选的颜色）返回 nil，照原样画。
    public init?(stored color: Int) {
        guard let match = Self.allCases.first(where: { $0.rawValue == color || $0.former == color }) else { return nil }
        self = match
    }

    /// 旁白念的名字。
    public var name: String {
        switch self {
        case .red: "红色"
        case .orange: "橙色"
        case .yellow: "黄色"
        case .green: "绿色"
        case .mint: "薄荷色"
        case .teal: "青绿色"
        case .cyan: "青色"
        case .blue: "蓝色"
        case .indigo: "靛色"
        case .purple: "紫色"
        case .pink: "粉色"
        case .brown: "棕色"
        }
    }

    /// 新建项目时默认选的：第一种还没用过的，都用过就从头来。
    public static func suggested(used colors: [Int]) -> ProjectColor {
        let used = Set(colors.compactMap(ProjectColor.init(stored:)))
        return allCases.first { !used.contains($0) } ?? .red
    }
}
