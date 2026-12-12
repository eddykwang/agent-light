import Foundation

public struct StatusSnapshot: Codable, Equatable {
    public let version: Int
    public let updatedAt: Date?
    public let sessions: [AgentSession]
    public let unavailableProviders: [String]?

    public init(version: Int, updatedAt: Date?, sessions: [AgentSession], unavailableProviders: [String]? = nil) {
        self.version = version
        self.updatedAt = updatedAt
        self.sessions = sessions
        self.unavailableProviders = unavailableProviders
    }

    public var aggregateStatus: AgentStatus {
        guard !sessions.isEmpty else {
            return unavailableProviders?.isEmpty == false ? .unknown : .idle
        }

        let statuses = sessions.map(\.status)

        if statuses.contains(.failed) {
            return .failed
        }

        if statuses.contains(.needsInput) {
            return .needsInput
        }

        if statuses.contains(.working) {
            return .working
        }

        if unavailableProviders?.isEmpty == false {
            return .unknown
        }

        if statuses.contains(.idle) {
            return .idle
        }

        return .unknown
    }

    public func visibleSessions(limit: Int) -> [AgentSession] {
        Array(
            sessions
                .sorted { lhs, rhs in
                    if lhs.status.aggregateRank != rhs.status.aggregateRank {
                        return lhs.status.aggregateRank > rhs.status.aggregateRank
                    }
                    let left = lhs.updatedAt ?? .distantPast
                    let right = rhs.updatedAt ?? .distantPast
                    return left > right
                }
                .prefix(limit)
        )
    }
}
