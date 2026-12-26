import Foundation

/// 侧边菜单列出来的东西，和边打字边筛（2026-12-26 Ralph 定）。
public struct MenuList: Equatable, Sendable {
    public struct Record: Equatable, Identifiable, Sendable {
        public let id: String
        /// 起过的名字，没起名是空的。
        public let name: String
        /// 对方说的语言，已经写成界面上的叫法。
        public let language: String
        /// 第一句话。
        public let sentence: String

        public init(id: String, name: String = "", language: String = "", sentence: String = "") {
            self.id = id
            self.name = name
            self.language = language
            self.sentence = sentence
        }

        fileprivate func matches(_ needle: String) -> Bool {
            [name, language, sentence].contains { $0.localizedCaseInsensitiveContains(needle) }
        }
    }

    public struct Folder: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let records: [Record]

        public init(id: String, name: String, records: [Record]) {
            self.id = id
            self.name = name
            self.records = records
        }
    }

    public let folders: [Folder]
    public let recents: [Record]

    public init(folders: [Folder] = [], recents: [Record] = []) {
        self.folders = folders
        self.recents = recents
    }

    /// 筛完还留着哪些。
    public struct Sifted: Equatable, Sendable {
        /// 没在筛：全都在。
        public let isAll: Bool
        public let folders: Set<String>
        public let records: Set<String>
        /// 「最近使用」里还有没有。
        public let hasRecents: Bool
        /// 一条都没有。
        public var isEmpty: Bool { !isAll && folders.isEmpty && records.isEmpty }

        public func has(folder id: String) -> Bool { isAll || folders.contains(id) }
        public func has(record id: String) -> Bool { isAll || records.contains(id) }
    }

    /// 名字、语言、第一句话都算。项目名对上了，里面的都留；只有里面某一条对上，就只留那一条。
    public func sift(_ query: String) -> Sifted {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return Sifted(isAll: true, folders: [], records: [], hasRecents: !recents.isEmpty) }
        var kept: Set<String> = [], records: Set<String> = []
        for folder in folders {
            let isWhole = folder.name.localizedCaseInsensitiveContains(needle)
            let hits = folder.records.filter { isWhole || $0.matches(needle) }
            if isWhole || !hits.isEmpty { kept.insert(folder.id) }
            records.formUnion(hits.map(\.id))
        }
        let late = recents.filter { $0.matches(needle) }
        records.formUnion(late.map(\.id))
        return Sifted(isAll: false, folders: kept, records: records, hasRecents: !late.isEmpty)
    }
}
