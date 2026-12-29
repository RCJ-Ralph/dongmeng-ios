/// 字母环两头不接（Z 后面没有 A），语言环首尾相接。外圈越过接缝时，字母分成一排一排往下数：
/// 0–25 是这一排的 A–Z，26 是下一排的 A。走过两排正中间（25.5），旧的一排淡出，新的一排淡入
/// （2026-12-29 Ralph），不倒着转一大圈，也不一帧换掉。
public enum LetterRows {
    /// 走到 `letter` 时露的是哪一排。
    public static func row(at letter: Double) -> Int { Int(((letter + 0.5) / 26).rounded(.down)) }

    /// 在第 `row` 排里的位置：0 是 A，25 是 Z；快出头时小于 0 或者大于 25。
    public static func place(of letter: Double, in row: Int) -> Double { letter - Double(row) * 26 }

    /// 同时要画的两排：露着的，和离得近的那一头外面的一排。
    public static func pair(at letter: Double, row: Int) -> [Int] {
        place(of: letter, in: row) < 12.5 ? [row - 1, row] : [row, row + 1]
    }

    /// 停在 `position`（语言下标，可以是小数、可以超出一圈）时走到哪个字母。`letters` 按转盘顺序，是每种语言的字母（0–25）。
    /// 同一个字母的几种语言之间不动，跨字母时按比例走，一直往前数、不折回。
    public static func letter(at position: Double, letters: [Int]) -> Double {
        guard !letters.isEmpty else { return 0 }
        let whole = position.rounded(.down), count = letters.count
        let turn = Int((whole / Double(count)).rounded(.down)), slot = Int(whole) - turn * count
        let start = letters[slot] + turn * 26
        let end = slot + 1 < count ? letters[slot + 1] + turn * 26 : letters[0] + (turn + 1) * 26
        return Double(start) + (position - whole) * Double(end - start)
    }
}
