import Foundation

/// 一句问候语一个字一个字打出来、删掉的节奏（画板「单向 ⇄ 面对面」，2026-12-26 Ralph 定）。
///
/// 一个词一口气敲出来，词和词之间停一下，标点后面停得更久；开头先顿一拍。中文、日文像拼音上屏，两个字两个字地出。
/// 每一下再带一点长短不齐，像人在打。删字像按住删除键：先删一个，顿一下，再越删越快。
public struct TypingRhythm: Equatable, Sendable {
    /// 一共几个字。
    public let count: Int
    /// 整句打完要多少秒。
    public let duration: Double
    /// 每个字什么时候出来，0 是开始，1 是打完。
    public let moments: [Double]
    /// 第几个字是空格、标点或者看不见的：打到它们手上没感觉。
    let quiet: Set<Int>

    public init(_ text: String) {
        let characters = Array(text)
        self.init(characters, wordStarts: Self.wordStarts(text))
    }

    /// 不分词的节奏：字数一样，只是词和词之间不停。分词第一次要从闪存里读词典，整句直接露出来时用不着等它。
    public init(unsplit text: String) {
        self.init(Array(text), wordStarts: [])
    }

    /// `wordStarts`：哪几个字是一个词的开头。
    init(_ characters: [Character], wordStarts: Set<Int>) {
        var sum = 0.0, run = 0
        var ends: [Double] = []
        for (index, character) in characters.enumerated() {
            let previous = index > 0 ? characters[index - 1] : nil
            let isHan = Self.isHan(character)
            let isStart = wordStarts.contains(index) || (isHan && run >= 2)
            let beat: Double
            if index == 0 {
                beat = 0.04
            } else if character == "\u{200B}" {
                beat = 0
            } else if Self.isMark(previous) || (previous == " " && index > 1 && Self.isMark(characters[index - 2])) {
                beat = 0.22
            } else if character == " " {
                beat = 0.035
            } else if Self.isMark(character) {
                beat = 0.08
            } else if isStart || previous == " " {
                beat = isHan ? 0.15 : 0.13
            } else if character == previous {
                beat = isHan ? 0.05 : 0.024
            } else {
                beat = isHan ? 0.055 : 0.028
            }
            run = isStart || index == 0 ? 1 : run + 1
            let code = Double(character.unicodeScalars.first?.value ?? 0)
            let noise = sin(Double(index + 1) * 12.9898 + code) * 43758.5453
            let uneven = 0.74 + 0.52 * (noise - noise.rounded(.down))
            // 两头慢一点，中间快一点。
            let arch = 1.14 - 0.34 * sin(.pi * (Double(index) + 0.5) / Double(characters.count))
            sum += beat * uneven * arch
            ends.append(sum)
        }
        count = characters.count
        quiet = Set(characters.indices.filter { Self.isMark(characters[$0]) || characters[$0].isWhitespace || characters[$0] == "\u{200B}" })
        duration = max(0.12, min(0.9, sum))
        moments = ends.map { $0 / (sum > 0 ? sum : 1) }
    }

    /// 单元测试用画板量出来的节奏。
    init(count: Int, duration: Double, moments: [Double]) {
        self.count = count
        quiet = []
        self.duration = duration
        self.moments = moments
    }

    /// 打到 `progress` 时，出来了几个字。
    public func written(at progress: Double) -> Int {
        if progress >= 1 { return count }
        guard progress > 0 else { return 0 }
        return moments.firstIndex { $0 > progress + 1e-6 } ?? count
    }

    /// 已经打出 `letters` 个字，是打到了哪。
    public func progress(written letters: Int) -> Double {
        letters > 0 && count > 0 ? moments[min(letters, count) - 1] : 0
    }

    /// 从 1 往回删到 `progress` 时，还剩几个字。
    public func left(at progress: Double) -> Int {
        if progress >= 1 { return count }
        guard progress > 0 else { return 0 }
        var letters = count
        while letters > 0, erased(count - letters + 1) <= 1 - progress + 1e-6 { letters -= 1 }
        return letters
    }

    /// 还剩 `letters` 个字，是删到了哪。
    public func progress(left letters: Int) -> Double {
        letters >= count ? 1 : letters <= 0 ? 0 : 1 - erased(count - letters)
    }

    /// 删掉的第几个字在整段里的时刻。
    func erased(_ number: Int) -> Double {
        number <= 1 ? 0.02 : 0.24 + 0.74 * pow(Double(number - 2) / Double(max(1, count - 2)), 0.72)
    }

    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
    }

    private static func isMark(_ character: Character?) -> Bool {
        guard let character else { return false }
        return "，。！？、…,.!?;:؟،।၊။".contains(character)
    }

    private static func wordStarts(_ text: String) -> Set<Int> {
        var starts: Set<Int> = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            starts.insert(text.distance(from: text.startIndex, to: range.lowerBound))
            // 词后面的空格、标点也另起一段。
            starts.insert(text.distance(from: text.startIndex, to: range.upperBound))
        }
        return starts
    }
}
