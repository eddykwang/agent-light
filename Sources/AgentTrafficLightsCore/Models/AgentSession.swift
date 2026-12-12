import Foundation

public struct AgentSession: Codable, Equatable, Identifiable {
    public let id: String
    public var identity: String { "\(provider):\(id)" }
    public let provider: String
    public let projectName: String
    public let status: AgentStatus
    public let detail: String?
    public let workspacePath: String?
    public let threadURL: URL?
    public let updatedAt: Date?
    /// Set only by a discrete turn-completion event. It is a
    /// monotonic, edge-triggered marker — independent of the wobble-prone `status` field — so
    /// notifiers can fire "task finished" exactly once per turn without debouncing.
    public let completedAt: Date?
    // Keep the whole-second date readable by older apps while preserving distinct quick turns.
    private let completionMilliseconds: Double?
    public var completionMarker: Date? {
        completionMilliseconds.flatMap { $0.isFinite ? Date(timeIntervalSince1970: $0 / 1_000) : nil } ?? completedAt
    }
    /// Event-backed sessions must not infer completion from interruption or disappearance.
    public let usesCompletionMarker: Bool?

    public init(id: String, provider: String, projectName: String, status: AgentStatus,
                detail: String?, workspacePath: String?, threadURL: URL?, updatedAt: Date?,
                completedAt: Date? = nil, usesCompletionMarker: Bool? = nil) {
        self.id = id
        self.provider = provider
        self.projectName = projectName
        self.status = status
        self.detail = detail
        self.workspacePath = workspacePath
        self.threadURL = threadURL
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.completionMilliseconds = completedAt.map { $0.timeIntervalSince1970 * 1_000 }
        self.usesCompletionMarker = usesCompletionMarker
    }

    public enum CodingKeys: String, CodingKey {
        case id, provider, projectName, status, detail, workspacePath
        case threadURL = "threadUrl"
        case updatedAt
        case completedAt, completionMilliseconds
        case usesCompletionMarker
    }

    /// Returns a copy with `completedAt` replaced — used when merging duplicate sessions so the
    /// completion marker survives deduplication of records for the same session.
    public func withCompletedAt(_ value: Date?) -> AgentSession {
        AgentSession(id: id, provider: provider, projectName: projectName, status: status,
                     detail: detail, workspacePath: workspacePath, threadURL: threadURL,
                     updatedAt: updatedAt, completedAt: value, usesCompletionMarker: usesCompletionMarker)
    }
}
