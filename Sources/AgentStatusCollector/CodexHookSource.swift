import Foundation
import AgentTrafficLightsCore

public struct CodexHookSource: SessionSource {
    public var providerName: String { "Codex (hooks)" }
    private let eventsRoot: String
    private let now: () -> Date
    /// Signal files older than this are treated as orphaned (e.g. a crashed session that
    /// never fired SessionEnd) and are pruned from disk.
    private let pruneAfter: TimeInterval

    public init(
        eventsRoot: String? = nil,
        now: @escaping () -> Date = Date.init,
        pruneAfter: TimeInterval = 60 * 60 * 24
    ) {
        self.eventsRoot = eventsRoot
            ?? ProcessInfo.processInfo.environment["AGENT_LIGHT_CODEX_HOOKS_DIR"]
            ?? "\(FileManager.default.homeDirectoryForCurrentUser.path)/.agent-traffic-lights/codex-hooks"
        self.now = now
        self.pruneAfter = pruneAfter
    }

    public func currentSessions() throws -> [RawSession] {
        let fm = FileManager.default
        let files = try missingDirectoryIsEmpty { try fm.contentsOfDirectory(atPath: eventsRoot) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let currentTime = now()

        return files
            .filter { $0.hasSuffix(".json") }
            .compactMap { file in
                let fileURL = URL(fileURLWithPath: eventsRoot).appendingPathComponent(file)
                guard let data = try? Data(contentsOf: fileURL),
                      let state = try? decoder.decode(CodexHookEventState.self, from: data) else {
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

                // Hooks run before Codex knows whether the client will actually show a prompt.
                let unconfirmedWait = state.status == .needsInput
                return RawSession(
                    id: state.sessionId,
                    provider: "codex",
                    projectName: (state.workspacePath as NSString).lastPathComponent,
                    workspacePath: state.workspacePath,
                    threadURL: URL(string: "codex://threads/\(state.sessionId)"),
                    fileURL: fileURL,
                    status: unconfirmedWait ? .working : state.status,
                    detail: unconfirmedWait ? "Codex is working" : state.detail,
                    updatedAt: state.updatedAt,
                    isEventSignal: true,
                    // Codex runs Stop before persisting the turn outcome, including on failure.
                    codexTurnID: state.turnId
                )
            }
    }
}
