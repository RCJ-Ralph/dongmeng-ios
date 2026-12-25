import Foundation

/// 拖内圈字母环时，外圈语言跟着停在哪。每个字母对着它下面的第一种语言，两个字母之间按比例走，
/// 所以松手前就看得到会落在哪种语言。一个字母下常有好几种，外圈因此转得比手快。
public struct LetterGear: Equatable, Sendable {
    private let stops: [Stop]

    private struct Stop: Equatable, Sendable {
        let letter: Double
        let index: Double
    }

    /// - Parameters:
    ///   - letters: 外圈每种语言的字母（0 = A），按外圈的顺序。
    ///   - enabled: 每种语言能不能选；不能选的只路过，不停。
    ///   - current: 起手时选着第几种。它的字母对着它自己，不对着第一种，刚按上去才不会跳。
    public init(letters: [Int], enabled: [Bool], current: Int) {
        var stops: [Stop] = []
        for (index, letter) in letters.enumerated() where index == current || (enabled.indices.contains(index) && enabled[index]) {
            if index != current, letters.indices.contains(current), letter == letters[current] { continue }
            // 字母不往后走的（排序和字母对不上的语言）不当停靠点，外圈不会倒着转。
            if let last = stops.last, Double(letter) <= last.letter { continue }
            stops.append(Stop(letter: Double(letter), index: Double(index)))
        }
        self.stops = stops
    }

    /// 字母环在 `letter`（带小数）时，外圈在第几种（带小数）。两头停在第一种、最后一个字母的第一种。
    public func index(at letter: Double) -> Double {
        guard let first = stops.first else { return 0 }
        guard letter > first.letter else { return first.index }
        guard let next = stops.firstIndex(where: { $0.letter > letter }) else { return stops[stops.count - 1].index }
        let from = stops[next - 1]
        let to = stops[next]
        return from.index + (to.index - from.index) * (letter - from.letter) / (to.letter - from.letter)
    }
}
