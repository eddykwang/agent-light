import Foundation
import AgentTrafficLightsCore

public struct ClaudeCodeHookSource: SessionSource {
    public var providerName: String { "Claude Code (hooks)" }
    private let eventsRoot: String
    private let now: () -> Date
    /// Signal files older than this are treated as orphaned (e.g. a crashed session that
    /// never fired SessionEnd) and are pruned from disk.
    private let pruneAfter: TimeInterval
    private let processCounts: () -> [String: Int]

    public init(
        eventsRoot: String? = nil,
        now: @escaping () -> Date = Date.init,
        pruneAfter: TimeInterval = 60 * 60 * 24,
        processCounts: @escaping () -> [String: Int] = LsofProcessChecker().claudeCodeProcessCounts
    ) {
        self.eventsRoot = eventsRoot
            ?? ProcessInfo.processInfo.environment["AGENT_LIGHT_CLAUDE_HOOKS_DIR"]
            ?? "\(FileManager.default.homeDirectoryForCurrentUser.path)/.agent-traffic-lights/claude-hooks"
        self.now = now
        self.pruneAfter = pruneAfter
        self.processCounts = processCounts
    }

    public func currentSessions() throws -> [RawSession] {
        let fm = FileManager.default
        let files = try missingDirectoryIsEmpty { try fm.contentsOfDirectory(atPath: eventsRoot) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let legacy = JSONDecoder()
        legacy.dateDecodingStrategy = .iso8601
        let currentTime = now()
        var counts: [String: Int]?

        return files
            .filter { $0.hasSuffix(".json") }
            .compactMap { file in
                let fileURL = URL(fileURLWithPath: eventsRoot).appendingPathComponent(file)
                guard let data = try? Data(contentsOf: fileURL),
                      let state = (try? decoder.decode(ClaudeHookEventState.self, from: data))
                        ?? (try? legacy.decode(ClaudeHookEventState.self, from: data)) else {
                    return nil
                }

                guard !state.sessionId.isEmpty, !state.workspacePath.isEmpty else {
                    return nil
                }

                // Prune orphaned signal files (crashed sessions that never sent SessionEnd).
                if currentTime.timeIntervalSince(state.endedAt ?? state.updatedAt) > (state.endedAt == nil ? pruneAfter : 60) {
                    try? fm.removeItem(at: fileURL)
                    return nil
                }

                let transcriptURL = state.transcriptPath.map(URL.init(fileURLWithPath:))
                // shortcut: a matching CLI process is only workspace-level evidence; use session/PID metadata if the provider exposes it reliably.
                let age = currentTime.timeIntervalSince(state.updatedAt)
                if state.endedAt == nil, age > 300,
                   !(transcriptURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
                       .map { currentTime.timeIntervalSince($0) <= 300 } ?? false) {
                    if counts == nil { counts = processCounts() }
                    if (counts?[LsofProcessChecker.normalizedPath(state.workspacePath)] ?? 0) == 0 {
                        return nil
                    }
                }
                let confirmedStop = state.pendingStopAt.flatMap {
                    currentTime.timeIntervalSince($0) >= ClaudeHookEventMapper.stopConfirmationDelay ? $0 : nil
                }
                let waitingForStop = state.pendingStopAt != nil && confirmedStop == nil
                return RawSession(
                    id: "claude-code:\(state.sessionId)",
                    provider: "claude-code",
                    projectName: (state.workspacePath as NSString).lastPathComponent,
                    workspacePath: state.workspacePath,
                    threadURL: transcriptURL,
                    fileURL: fileURL,
                    status: waitingForStop ? .working : state.status,
                    detail: waitingForStop ? "Confirming Claude Code turn completion" : state.detail,
                    updatedAt: state.updatedAt,
                    isEventSignal: true,
                    completedAt: confirmedStop ?? state.completedAt
                )
            }
    }
}
