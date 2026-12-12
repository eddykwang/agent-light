import AgentTrafficLightsCore
import Combine
import Foundation

@MainActor
final class StatusStore: ObservableObject {
    nonisolated static let defaultFileStaleAfter: TimeInterval = 15

    @Published private(set) var aggregateStatus: AgentStatus = .unknown
    @Published private(set) var visibleSessions: [AgentSession] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var message: String = "No status file loaded"
    private(set) var snapshot: StatusSnapshot?

    private let parser: StatusParser
    private let now: () -> Date
    private let staleAfter: TimeInterval
    private var lastFileSignature: FileSignature?
    private var lastPath: String?

    init(
        parser: StatusParser = StatusParser(),
        now: @escaping () -> Date = Date.init,
        staleAfter: TimeInterval = StatusStore.defaultFileStaleAfter
    ) {
        self.parser = parser
        self.now = now
        self.staleAfter = staleAfter
    }

    @discardableResult
    func reload(from path: String) -> Bool {
        let previous = snapshot
        readStatus(from: path)
        return snapshot != previous
    }

    private func readStatus(from path: String) {
        guard FileManager.default.fileExists(atPath: path) else {
            lastFileSignature = nil
            publish(aggregateStatus: .unknown, visibleSessions: [], lastUpdated: nil, message: "Status file not found")
            return
        }

        do {
            let fileSignature = try FileSignature(path: path)
            if path == lastPath, fileSignature == lastFileSignature {
                if let updatedAt = lastUpdated { _ = expireIfNeeded(updatedAt) }
                return
            }

            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            switch parser.parse(data: data) {
            case .success(let snapshot):
                lastFileSignature = fileSignature
                lastPath = path

                if let updatedAt = snapshot.updatedAt, expireIfNeeded(updatedAt) { return }

                let sessionCount = snapshot.sessions.count
                let sessionMessage = sessionCount == 1 ? "1 agent session" : "\(sessionCount) agent sessions"
                let unavailable = (snapshot.unavailableProviders ?? []).joined(separator: ", ")
                let summary = snapshot.sessions.isEmpty ? "No active agent sessions" : sessionMessage
                publish(
                    aggregateStatus: snapshot.aggregateStatus,
                    visibleSessions: snapshot.visibleSessions(limit: 5),
                    lastUpdated: snapshot.updatedAt,
                    message: unavailable.isEmpty ? summary : "\(sessionMessage) · Unable to read: \(unavailable)",
                    snapshot: snapshot
                )
            case .failure(let error):
                lastFileSignature = nil
                publish(aggregateStatus: .unknown, visibleSessions: [], lastUpdated: nil, message: "Invalid status JSON: \(error.localizedDescription)")
            }
        } catch {
            lastFileSignature = nil
            publish(aggregateStatus: .unknown, visibleSessions: [], lastUpdated: nil, message: "Could not read status file: \(error.localizedDescription)")
        }
    }

    private func expireIfNeeded(_ updatedAt: Date) -> Bool {
        guard now().timeIntervalSince(updatedAt) > staleAfter else { return false }
        if snapshot != nil || message != "Status file is stale" {
            publish(aggregateStatus: .unknown, visibleSessions: [], lastUpdated: updatedAt, message: "Status file is stale")
        }
        return true
    }

    private func publish(
        aggregateStatus: AgentStatus,
        visibleSessions: [AgentSession],
        lastUpdated: Date?,
        message: String,
        snapshot: StatusSnapshot? = nil
    ) {
        self.snapshot = snapshot
        guard self.aggregateStatus != aggregateStatus
            || self.visibleSessions != visibleSessions
            || self.lastUpdated != lastUpdated
            || self.message != message
        else {
            return
        }

        self.aggregateStatus = aggregateStatus
        self.visibleSessions = visibleSessions
        self.lastUpdated = lastUpdated
        self.message = message
    }
}

private struct FileSignature: Equatable {
    let modificationDate: Date?
    let inode: UInt64?
    let size: UInt64

    init(path: String) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        self.modificationDate = attributes[.modificationDate] as? Date
        self.inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        self.size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
    }
}
