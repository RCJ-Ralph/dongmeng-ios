import Foundation

/// 录音时另外占着一小块地方，停下就还回去。
///
/// 录的时候写的是没压缩的声音，停下才压小；压小之前新旧两份都在，存档也要重写一遍。手机要是被录音写到一点不剩，
/// 这些都写不成，录好的那段就放不了。先占着，写不下时放掉，正好够收尾。
///
/// 文件一打开就从文件夹里拿掉：App 中途被关掉，系统自己收回，不会留下垃圾。
public final class RecordingRoom {
    /// 存档重写一遍、再说几句话要用的。
    public static let base = 4_000_000
    /// 没压缩的每秒 32 KB，压好的每秒 4 KB，是八分之一；占六分之一，多留一点。
    static let share = 6
    static let block = 262_144
    private static let filling = Data(repeating: 0x5A, count: block)

    public private(set) var held = 0
    private var handle: FileHandle?

    public init() {}

    /// 录了 `recorded` 个字节，该占多少。
    public static func size(recorded: Int) -> Int { base + recorded / share }

    public func open(in folder: URL) throws {
        release()
        let url = folder.appendingPathComponent(UUID().uuidString + ".room")
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        handle = try FileHandle(forWritingTo: url)
    }

    /// 录得越长占得越多。占不到就报错：再录下去也收不了尾。
    public func hold(recorded: Int) throws {
        guard let handle else { return }
        while held < Self.size(recorded: recorded) {
            try handle.write(contentsOf: Self.filling)
            held += Self.block
        }
    }

    public func release() {
        try? handle?.close()
        handle = nil
        held = 0
    }
}
