import Foundation
import AgentTrafficLightsCore

/// A session as observed by a source, before liveness filtering.
public struct RawSession: Equatable {
    public let id: String
    public let provider: String
    public let projectName: String
    public let workspacePath: String
    public let threadURL: URL?
    /// The transcript/rollout file URL, used exclusively by `LivenessFilter` implementations.
    /// This field is collector-internal and is NOT persisted to `AgentSession` or `status.json`.
    public let fileURL: URL
    /// Event signal sources (such as Claude Code hooks) already encode the latest known
    /// lifecycle state. Liveness should trust them until their source prunes them.
    public let isEventSignal: Bool
    public let status: AgentStatus
    public let detail: String
    public let updatedAt: Date
    /// Set only by a discrete turn-completion event (the Claude Code `Stop` hook). Carried
    /// through merging so a "task finished" notification can be edge-triggered on it.
    public let completedAt: Date?
    let codexTurnID: String?
    let codexEventAt: Date?

    public init(id: String, provider: String, projectName: String, workspacePath: String,
                threadURL: URL?, fileURL: URL, status: AgentStatus, detail: String, updatedAt: Date,
                isEventSignal: Bool = false, completedAt: Date? = nil,
                codexTurnID: String? = nil, codexEventAt: Date? = nil) {
        self.id = id
        self.provider = provider
        self.projectName = projectName
        self.workspacePath = workspacePath
        self.threadURL = threadURL
        self.fileURL = fileURL
        self.isEventSignal = isEventSignal
        self.status = status
        self.detail = detail
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.codexTurnID = codexTurnID
        self.codexEventAt = codexEventAt
    }

    /// Returns a copy with `completedAt` replaced — used when merging duplicate sessions so the
    /// completion marker survives even when a different source wins the status field.
    public func withCompletedAt(_ value: Date?) -> RawSession {
        RawSession(id: id, provider: provider, projectName: projectName, workspacePath: workspacePath,
                   threadURL: threadURL, fileURL: fileURL, status: status, detail: detail,
                   updatedAt: updatedAt, isEventSignal: isEventSignal, completedAt: value,
                   codexTurnID: codexTurnID, codexEventAt: codexEventAt)
    }

    /// Converts to `AgentSession` for writing to `status.json`.
    /// Note: `fileURL` is intentionally dropped — it is a collector-internal liveness detail.
    public func toAgentSession(status: AgentStatus? = nil, detail: String? = nil) -> AgentSession {
        AgentSession(id: id, provider: provider, projectName: projectName, status: status ?? self.status,
                     detail: detail ?? self.detail, workspacePath: workspacePath, threadURL: threadURL,
                     updatedAt: updatedAt, completedAt: completedAt,
                     usesCompletionMarker: isEventSignal || provider == "codex" ? true : nil)
    }

}

public protocol SessionSource {
    var providerName: String { get }
    func currentSessions() throws -> [RawSession]
}

public extension SessionSource {
    var providerName: String { String(describing: Self.self) }
}

func missingDirectoryIsEmpty(_ list: () throws -> [String]) throws -> [String] {
    do { return try list() }
    catch let error as NSError
        where error.domain == NSCocoaErrorDomain && [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(error.code) {
        return []
    }
}
