import Foundation

/// 面对面说一句的时长。按住和锁住都不限时，松手或再点一下才结束（2026-12-26 Ralph 定，取代最长 25 秒）。
public enum TalkTurn {
    /// 按住不到这么久算误碰，不出句子，也不送去翻译。
    public static let minimum: TimeInterval = 0.2
    /// 收到的声音够一句，不是误碰。
    public static func isSaid(samples: Int) -> Bool { samples >= Int(minimum * Double(AudioFormat.sampleRate)) }
    /// 短频快滑过去、一直没听到人说话：满这么久才去连翻译服务。不到这么久就滑走、松手的，不送去翻。
    /// 翻译引擎整个账号每分钟只能新开 10 条连接，不说话来回滑会把名额用掉（2026-12-31 Ralph：「要优化」）。
    /// 比来回滑时每边停的 0.3 到 0.6 秒长一点；再长，说得很轻又很短的「嗯」漏掉的就多。
    public static let linkAfter: TimeInterval = 0.8
    /// 滑过去的这一轮该去连了：听到有人说话，或者录满了。
    public static func isWorthLinking(heard: Bool, samples: Int) -> Bool {
        heard || samples >= Int(linkAfter * Double(AudioFormat.sampleRate))
    }
    /// 点了「结束并保存」，正在翻的最后一句最多等这么久（2026-12-30 Ralph 定，原来 5 秒）。系统先收回后台时间的话，以系统为准。
    public static let lastWait: TimeInterval = 20
    /// 单向翻译说到一半停下时补多久安静，让服务器把那半句收尾。
    public static let hush: TimeInterval = 1.5
    /// 锁住以后，连续这么久没人说话，蓝边开始收短。
    public static let quiet: TimeInterval = 30
    /// 蓝边收短要这么久，收完就结束；途中又有人说话就恢复整圈。
    public static let ending: TimeInterval = 5

    /// 一条连接至少说这么久才换下一条。以前一句最长就是 25 秒，这么长翻译服务一直收得下。
    static let steady: TimeInterval = 25
    /// 停顿这么久，就在这里换。
    static let pause: TimeInterval = 0.6
    /// 授权只剩这么久时，短一点的停顿也换。
    static let hurry: TimeInterval = 45
    static let shortPause: TimeInterval = 0.25
    /// 授权只剩这么久还没有停顿，也要换：再晚，最后几句来不及翻完。
    static let lastCall: TimeInterval = 15
}

/// 说得很久时：在停顿的地方换一条连接接着翻；锁住以后没人说话，自己结束。按收到的声音计时，不看钟。
public struct TalkPace: Sendable {
    public enum Next: Equatable, Sendable {
        case keep
        /// 从这里起换一条新连接，声音不断。
        case split
        /// 锁住以后太久没人说话。
        case end
    }

    private var activity = SpeechActivity()
    private var segment: TimeInterval = 0
    private var pause: TimeInterval = 0
    private var quiet: TimeInterval = 0
    /// 这一段里有人说过话。
    public private(set) var hasSpeech = false
    /// 从锁上那一刻起算安静了多久。
    public var isLocked = false {
        didSet { if isLocked != oldValue { quiet = 0 } }
    }

    public init() {}

    /// 蓝边正在收短。
    public var isEnding: Bool { isLocked && quiet >= TalkTurn.quiet }

    /// 已经安静了多久。
    public var quietFor: TimeInterval { quiet }

    /// `timeLeft`：这一段用的授权还剩几秒；还没拿到授权时是 nil。
    public mutating func feed(_ samples: [Int16], timeLeft: TimeInterval?) -> Next {
        guard !samples.isEmpty else { return .keep }
        let seconds = Double(samples.count) / Double(AudioFormat.sampleRate)
        segment += seconds
        if activity.feed(samples) {
            heard()
        } else {
            pause += seconds
            quiet += seconds
        }
        if isLocked, quiet >= TalkTurn.quiet + TalkTurn.ending { return .end }
        // 手机时间不准时也不会一直换：每段至少这么长。
        guard segment >= TalkTurn.steady else { return .keep }
        let left = timeLeft ?? .infinity
        if left <= TalkTurn.lastCall { return .split }
        guard hasSpeech else { return .keep }
        return pause >= (left <= TalkTurn.hurry ? TalkTurn.shortPause : TalkTurn.pause) ? .split : .keep
    }

    /// 有人在说：听到了，或者出字了（声音很轻时靠它）。
    public mutating func heard() {
        hasSpeech = true
        pause = 0
        quiet = 0
    }

    /// 换到了新的一段。安静了多久接着算。
    public mutating func beginSegment() {
        segment = 0
        pause = 0
        hasSpeech = false
    }
}

/// 听有没有人在说话。底噪跟着环境走：吵的地方要比周围明显更响才算。
struct SpeechActivity: Sendable {
    private static let window = AudioFormat.sampleRate / 50
    /// 再安静，也要响过这么多才算。
    private static let least = 120.0
    private static let ratio = 2.5
    private static let highestFloor = 2_000.0
    /// 一直很响时，底噪每 4 秒翻一倍。
    private static let rise = pow(2, 0.02 / 4)

    private static let lowestFloor = 30.0

    private var floor = 60.0
    private var sum = 0.0
    private var count = 0
    private var loud = 0

    /// 这一批里有没有人在说。连续 60 毫秒才算，碰一下桌子不算。
    mutating func feed(_ samples: [Int16]) -> Bool {
        var speaks = false
        for sample in samples {
            sum += Double(sample) * Double(sample)
            count += 1
            guard count == Self.window else { continue }
            let level = (sum / Double(count)).squareRoot()
            sum = 0
            count = 0
            loud = level > max(Self.least, floor * Self.ratio) ? loud + 1 : 0
            if loud >= 3 { speaks = true }
            floor = level < floor ? max(Self.lowestFloor, floor + (level - floor) * 0.3) : min(Self.highestFloor, floor * Self.rise, max(level, Self.lowestFloor))
        }
        return speaks
    }
}
