import SwiftUI

/// 侧边菜单（80:6848）和设置首页（466:35768）用的 Lucide 图标，path 从 Figma 组件导出（2026-12-16）。
/// 26 的 viewBox 是设计稿里 26 尺寸的实例导出的，24 的是组件原尺寸；线宽都是 2。
extension FigmaIcon {
    private static let box26 = CGSize(width: 26, height: 26)
    private static let box24 = CGSize(width: 24, height: 24)
    private static let box20 = CGSize(width: 20, height: 20)

    static func plus(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M5.41667 13H20.5833", "M13 5.41663V20.5833"], viewBox: box26, stroke: 2, color: color)
    }

    static func search(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M20.5833 11.9167C20.5833 16.7031 16.7031 20.5833 11.9167 20.5833C7.1302 20.5833 3.25 16.7031 3.25 11.9167C3.25 7.1302 7.1302 3.25 11.9167 3.25C16.7031 3.25 20.5833 7.1302 20.5833 11.9167Z",
            "M22.75 22.75L18.0483 18.0483",
        ], viewBox: box26, stroke: 2, color: color)
    }

    static func archive(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M3.25001 3.25H22.75C23.3483 3.25 23.8333 3.73502 23.8333 4.33333V7.58333C23.8333 8.18164 23.3483 8.66667 22.75 8.66667H3.25001C2.6517 8.66667 2.16667 8.18164 2.16667 7.58333V4.33333C2.16667 3.73502 2.6517 3.25 3.25001 3.25Z",
            "M4.33333 8.66675V20.5834C4.33333 21.158 4.5616 21.7091 4.96793 22.1155C5.37426 22.5218 5.92536 22.7501 6.49999 22.7501H19.5C20.0746 22.7501 20.6257 22.5218 21.0321 22.1155C21.4384 21.7091 21.6667 21.158 21.6667 20.5834V8.66675",
            "M10.8333 13H15.1667",
        ], viewBox: box26, stroke: 2, color: color)
    }

    /// `Icon / ChevronLeft`（3:8），圆形按键里画 26。
    static func chevronLeft(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M16.25 19.5L9.75 13L16.25 6.5"], viewBox: box26, stroke: 2, color: color)
    }

    /// `Icon / List`（18:1516），Lucide list，24 的 viewBox 放大到 26。存档顶部栏「视图」键。
    static func list(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M3.25 13L3.26 13", "M3.25 19.5L3.26 19.5", "M3.25 6.5L3.26 6.5",
                       "M8.667 13L22.75 13", "M8.667 19.5L22.75 19.5", "M8.667 6.5L22.75 6.5"],
               viewBox: box26, stroke: 2, color: color)
    }

    /// `Icon / ChevronRight`，20 的 viewBox。
    static func chevronRight(color: Color = LT.Color.chevron) -> some View {
        Stroke(draws: ["M7.5 15L12.5 10L7.5 5"], viewBox: box20, stroke: 2, color: color)
    }

    static func close(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M19.5 6.5L6.5 19.5", "M6.5 6.5L19.5 19.5"], viewBox: box26, stroke: 2, color: color)
    }

    static func sliders(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: ["M21 5L14 5", "M10 5L3 5", "M21 12L12 12", "M8 12L3 12", "M21 19L16 19", "M12 19L3 19", "M14 3L14 7", "M8 10L8 14", "M16 17L16 21"],
               viewBox: CGSize(width: 24, height: 24), stroke: 1.85, color: color)
    }

    /// 喇叭（Lucide volume-2）。`SVGPath` 不认圆弧，已经换成曲线。
    static func speaker(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M11 4.702C11 4.417 10.828 4.161 10.565 4.052C10.301 3.943 9.999 4.003 9.797 4.204L6.413 7.587C6.149 7.852 5.79 8.001 5.416 8L3 8C2.448 8 2 8.448 2 9L2 15C2 15.552 2.448 16 3 16L5.416 16C5.79 15.999 6.149 16.148 6.413 16.413L9.796 19.797C9.998 19.999 10.301 20.06 10.565 19.95C10.829 19.841 11 19.583 11 19.298Z",
            "M16 9C17.333 10.778 17.333 13.222 16 15",
            "M19.364 18.364C21.052 16.676 22 14.387 22 12C22 9.613 21.052 7.324 19.364 5.636",
        ], viewBox: CGSize(width: 24, height: 24), stroke: 1.85, color: color)
    }

    static func circleUser(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M19.5 21.6667C19.5 19.9427 18.8152 18.2894 17.5962 17.0705C16.3772 15.8515 14.7239 15.1667 13 15.1667C11.2761 15.1667 9.62279 15.8515 8.40381 17.0705C7.18482 18.2894 6.5 19.9427 6.5 21.6667",
            "M17.3334 10.8333C17.3334 13.2266 15.3933 15.1667 13.0001 15.1667C10.6068 15.1667 8.66675 13.2266 8.66675 10.8333C8.66675 8.4401 10.6068 6.5 13.0001 6.5C15.3933 6.5 17.3334 8.4401 17.3334 10.8333Z",
            "M23.8334 13C23.8334 18.9831 18.9832 23.8333 13.0001 23.8333C7.017 23.8333 2.16675 18.9831 2.16675 13C2.16675 7.0169 7.017 2.16666 13.0001 2.16666C18.9832 2.16666 23.8334 7.0169 23.8334 13Z",
        ], viewBox: box26, stroke: 2, color: color)
    }

    static func creditCard(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M4.33341 5.41669H21.6667C22.8634 5.41669 23.8334 6.38674 23.8334 7.58335V18.4167C23.8334 19.6133 22.8634 20.5834 21.6667 20.5834H4.33341C3.1368 20.5834 2.16675 19.6133 2.16675 18.4167V7.58335C2.16675 6.38674 3.1368 5.41669 4.33341 5.41669Z",
            "M2.16675 10.8333H23.8334",
        ], viewBox: box26, stroke: 2, color: color)
    }

    /// `Icon / Clock`（组件库 18:1558），24 的 viewBox。用量页「剩余」。
    static func clock(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M22 12C22 17.5228 17.5228 22 12 22C6.47715 22 2 17.5228 2 12C2 6.47715 6.47715 2 12 2C17.5228 2 22 6.47715 22 12Z",
            "M12 6V12L16 14",
        ], viewBox: box24, stroke: 2, color: color)
    }

    static func chartLine(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M3.25 3.25V20.5833C3.25 21.158 3.47827 21.7091 3.8846 22.1154C4.29093 22.5217 4.84203 22.75 5.41667 22.75H22.75",
            "M20.5833 9.75L15.1666 15.1667L10.8333 10.8333L7.58325 14.0833",
        ], viewBox: box26, stroke: 2, color: color)
    }

    static func shieldCheck(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M20 13C20 18 16.5 20.5 12.34 21.95C12.1222 22.0238 11.8855 22.0203 11.67 21.94C7.5 20.5 4 18 4 13V5.99999C4 5.73478 4.10536 5.48042 4.29289 5.29289C4.48043 5.10535 4.73478 4.99999 5 4.99999C7 4.99999 9.5 3.79999 11.24 2.27999C11.4519 2.09899 11.7214 1.99954 12 1.99954C12.2786 1.99954 12.5481 2.09899 12.76 2.27999C14.51 3.80999 17 4.99999 19 4.99999C19.2652 4.99999 19.5196 5.10535 19.7071 5.29289C19.8946 5.48042 20 5.73478 20 5.99999V13Z",
            "M9 12L11 14L15 10",
        ], viewBox: box24, stroke: 2, color: color)
    }

    static func info(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M22 12C22 17.5228 17.5228 22 12 22C6.47715 22 2 17.5228 2 12C2 6.47715 6.47715 2 12 2C17.5228 2 22 6.47715 22 12Z",
            "M12 16V12",
            "M12 8H12.01",
        ], viewBox: box24, stroke: 2, color: color)
    }

    /// Lucide `box`（登录设备页虚拟机角标）。
    static func box(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M21 8C20.9996 7.64928 20.9071 7.30481 20.7315 7.00116C20.556 6.69752 20.3037 6.44536 20 6.27L13 2.27C12.696 2.09446 12.3511 2.00205 12 2.00205C11.6489 2.00205 11.304 2.09446 11 2.27L4 6.27C3.69626 6.44536 3.44398 6.69752 3.26846 7.00116C3.09294 7.30481 3.00036 7.64928 3 8V16C3.00036 16.3507 3.09294 16.6952 3.26846 16.9988C3.44398 17.3025 3.69626 17.5546 4 17.73L11 21.73C11.304 21.9055 11.6489 21.9979 12 21.9979C12.3511 21.9979 12.696 21.9055 13 21.73L20 17.73C20.3037 17.5546 20.556 17.3025 20.7315 16.9988C20.9071 16.6952 20.9996 16.3507 21 16V8Z",
            "M12 22V12",
            "M3.29 7L12 12L20.71 7",
        ], viewBox: box24, stroke: 2, color: color)
    }

    /// Lucide `circle-check`（登录设备页本机行尾，绿色）。
    static func circleCheck(color: Color = LT.Color.success) -> some View {
        Stroke(draws: [
            "M23.8333 13C23.8333 18.9831 18.9831 23.8333 13 23.8333C7.01691 23.8333 2.16667 18.9831 2.16667 13C2.16667 7.01691 7.01691 2.16667 13 2.16667C18.9831 2.16667 23.8333 7.01691 23.8333 13Z",
            "M9.75 13L11.9167 15.1667L16.25 10.8333",
        ], viewBox: box26, stroke: 2, color: color)
    }

    /// Lucide `monitor-smartphone`（安全页「登录设备」行，Figma 21:685）。
    static func monitorSmartphone(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M19.5 8.66667V6.5C19.5 5.92536 19.2717 5.37426 18.8654 4.96794C18.4591 4.56161 17.908 4.33333 17.3333 4.33333H4.33333C3.7587 4.33333 3.2076 4.56161 2.80127 4.96794C2.39494 5.37426 2.16667 5.92536 2.16667 6.5V14.0833C2.16667 14.658 2.39494 15.2091 2.80127 15.6154C3.2076 16.0217 3.7587 16.25 4.33333 16.25H13",
            "M10.8333 20.5833V16.2933",
            "M7.58333 20.5833H13",
            "M19.5 13H21.6667C22.8633 13 23.8333 13.97 23.8333 15.1667V21.6667C23.8333 22.8633 22.8633 23.8333 21.6667 23.8333H19.5C18.3034 23.8333 17.3333 22.8633 17.3333 21.6667V15.1667C17.3333 13.97 18.3034 13 19.5 13Z",
        ], viewBox: box26, stroke: 2, color: color)
    }

    static func logOut(color: Color = LT.Color.icon) -> some View {
        Stroke(draws: [
            "M9 21H5C4.46957 21 3.96086 20.7893 3.58579 20.4142C3.21071 20.0391 3 19.5304 3 19V5C3 4.46957 3.21071 3.96086 3.58579 3.58579C3.96086 3.21071 4.46957 3 5 3H9",
            "M16 17L21 12L16 7",
            "M21 12H9",
        ], viewBox: box24, stroke: 2, color: color)
    }
}
