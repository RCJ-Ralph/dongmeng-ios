import Foundation

// 历史同步接口（livetrans-backend：cloud-api/API.md「Encrypted history sync」、internal/http/history.go）。
// 服务器没开历史（HISTORY_ENABLED 没设）时这几个接口都是 404，App 当作「云端历史未开通」，只存本机。
// payload 是标准 base64 的明文（只在 TLS 里传），服务器落库前按用户加密。

/// 本机待上传队列里也存这个（`HistoryLibrary.outbox`），所以可编解码。
public struct HistoryOperation: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case turnUpsert = "turn.upsert"
        case sessionDelete = "session.delete"
        case titlePatch = "title.patch"
        /// 项目（迁移 000021）：建或改项目、删项目、把会话移进 / 移出项目。
        case projectUpsert = "project.upsert"
        case projectDelete = "project.delete"
        case sessionProject = "session.project"

        public var isProject: Bool { self == .projectUpsert || self == .projectDelete || self == .sessionProject }
    }

    public var operationId: String
    public var kind: Kind
    /// 项目操作（project.upsert / project.delete）不带。
    public var sessionId: String?
    public var turnId: String?
    /// project.upsert / project.delete 是这个项目；session.project 是要移进的项目，nil 是移出。
    public var projectId: String?
    /// 标准 base64；`session.delete`、`project.delete`、`session.project` 不带。
    public var payload: String?

    public init(operationId: String, kind: Kind, sessionId: String?, turnId: String? = nil, projectId: String? = nil, payload: String? = nil) {
        self.operationId = operationId
        self.kind = kind
        self.sessionId = sessionId
        self.turnId = turnId
        self.projectId = projectId
        self.payload = payload
    }

    public static func upsertTurn(sessionId: String, turnId: String, plaintext: Data, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .turnUpsert, sessionId: sessionId, turnId: turnId, payload: plaintext.base64EncodedString())
    }

    public static func patchTitle(sessionId: String, title: String, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .titlePatch, sessionId: sessionId, turnId: nil, payload: Data(title.utf8).base64EncodedString())
    }

    public static func deleteSession(sessionId: String, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .sessionDelete, sessionId: sessionId, turnId: nil, payload: nil)
    }

    public static func upsertProject(_ project: HistoryProject, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .projectUpsert, sessionId: nil, projectId: project.id,
              payload: project.document().base64EncodedString())
    }

    public static func deleteProject(_ projectId: String, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .projectDelete, sessionId: nil, projectId: projectId)
    }

    public static func moveSession(_ sessionId: String, to projectId: String?, operationId: String = UUID().uuidString.lowercased()) -> Self {
        .init(operationId: operationId, kind: .sessionProject, sessionId: sessionId, projectId: projectId)
    }
}

/// GET /history/sync/pull 的一条变更。会话或这一轮有 `deletedAt` 就是删除（终态），本机跟着删。
public struct HistoryChange: Decodable, Equatable, Sendable {
    public struct Session: Decodable, Equatable, Sendable {
        public var id: String
        public var createdAt: Date
        public var deletedAt: Date?
        public var title: String?
        public var titleUpdatedAt: Date?
        /// 只有带 `projects=1` 拉取时才有意义（null = 不在项目里）。
        public var projectId: String?
    }

    /// 项目变更（带 `projects=1` 拉取才有）。有 `deletedAt` 就是删除（终态）。
    public struct Project: Decodable, Equatable, Sendable {
        public var id: String
        public var createdAt: Date
        public var updatedAt: Date
        public var deletedAt: Date?
        /// 标准 base64 的项目 JSON（名称、颜色、默认语言）。删除了的没有。
        public var payload: String?

        public var document: Data? { payload.flatMap { Data(base64Encoded: $0) } }
    }

    public struct Turn: Decodable, Equatable, Sendable {
        public var id: String
        public var sessionId: String
        public var createdAt: Date
        public var deletedAt: Date?
        /// 标准 base64 的明文。删除了的这一轮没有。
        public var payload: String?

        public var plaintext: Data? { payload.flatMap { Data(base64Encoded: $0) } }
    }

    public var cursor: Int64
    /// 只改项目的变更没有会话。
    public var session: Session?
    public var turn: Turn?
    public var project: Project?
}

public struct HistoryPage: Decodable, Equatable, Sendable {
    public var changes: [HistoryChange]
    /// 原样存下，下次拉取带上。只有把这一页的变更全部应用完才能存。
    public var nextCursor: Int64
    public var hasMore: Bool
}

extension CloudAPIClient {
    /// 一次最多 100 条。operation_id 是幂等键，重试时用同一个。
    @discardableResult
    public func pushHistory(_ operations: [HistoryOperation], during signIn: Int? = nil) async throws -> [Int64] {
        precondition(operations.count <= 100, "历史推送一次最多 100 条")
        struct Body: Encodable { let operations: [HistoryOperation] }
        struct Result: Decodable { let cursors: [Int64] }
        let result: Result = try await send("history/sync/push", method: "POST", body: Body(operations: operations), during: signIn)
        return result.cursors
    }

    /// `includeProjects`：带 `projects=1`，服务器才回项目变更和会话的 `project_id`。
    /// 还没部署项目（迁移 000021）的服务器不认这个参数，会回 400。
    public func pullHistory(after cursor: Int64, includeProjects: Bool = false, during signIn: Int? = nil) async throws -> HistoryPage {
        var query = [URLQueryItem(name: "cursor", value: String(max(cursor, 0)))]
        if includeProjects { query.append(URLQueryItem(name: "projects", value: "1")) }
        return try await send("history/sync/pull", method: "GET", body: Optional<String>.none, query: query, during: signIn)
    }

    @discardableResult
    public func deleteHistorySession(_ sessionId: String, idempotencyKey: String = UUID().uuidString.lowercased()) async throws -> Int64 {
        struct Result: Decodable { let cursor: Int64 }
        let result: Result = try await send("history/sessions/\(sessionId)", method: "DELETE", body: Optional<String>.none,
                                            headers: ["Idempotency-Key": idempotencyKey])
        return result.cursor
    }

    @discardableResult
    public func renameHistorySession(_ sessionId: String, title: String, operationId: String = UUID().uuidString.lowercased()) async throws -> Int64 {
        struct Body: Encodable { let operationId: String; let title: String }
        struct Result: Decodable { let cursor: Int64 }
        let result: Result = try await send("history/sessions/\(sessionId)/title", method: "PATCH",
                                            body: Body(operationId: operationId, title: title))
        return result.cursor
    }
}
