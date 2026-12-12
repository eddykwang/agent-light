import Foundation

public struct CodexHookEventState: Codable, Equatable {
    public let version: Int
    public let sessionId: String
    public let status: AgentStatus
    public let detail: String
    public let workspacePath: String
    public let transcriptPath: String?
    public let updatedAt: Date
    /// Set only for turn-completion events (`Stop`). A monotonic marker that lets the app
    /// edge-trigger a "task finished" notification exactly once, independent of `status`.
    public let completedAt: Date?
    public let turnId: String?
    public let completedTurnId: String?
    public let endedAt: Date?
    public let interruptedTurnId: String?
    public let pendingAsyncInput: Bool?

    public init(
        version: Int = 1,
        sessionId: String,
        status: AgentStatus,
        detail: String,
        workspacePath: String,
        transcriptPath: String?,
        updatedAt: Date,
        completedAt: Date? = nil,
        turnId: String? = nil,
        completedTurnId: String? = nil,
        endedAt: Date? = nil,
        interruptedTurnId: String? = nil,
        pendingAsyncInput: Bool? = nil
    ) {
        self.version = version
        self.sessionId = sessionId
        self.status = status
        self.detail = detail
        self.workspacePath = workspacePath
        self.transcriptPath = transcriptPath
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.turnId = turnId
        self.completedTurnId = completedTurnId
        self.endedAt = endedAt
        self.interruptedTurnId = interruptedTurnId
        self.pendingAsyncInput = pendingAsyncInput
    }
}
