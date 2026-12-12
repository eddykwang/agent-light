import Foundation

public protocol ProcessChecker {
    func openCodexRolloutPaths() -> Set<String>
    func claudeCodeProcessCounts() -> [String: Int]
}

public extension ProcessChecker {
    func claudeCodeProcessCounts() -> [String: Int] { [:] }
}

public struct LsofProcessChecker: ProcessChecker {
    public init() {}

    public func openCodexRolloutPaths() -> Set<String> {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-nP", "-c", "codex", "-c", "Codex", "-Fn"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [] }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        proc.waitUntilExit()
        return Set(output.split(separator: "\n").compactMap {
            guard $0.hasPrefix("n/"), $0.hasSuffix(".jsonl") else { return nil }
            return URL(fileURLWithPath: String($0.dropFirst())).standardizedFileURL.path
        })
    }

    public func claudeCodeProcessCounts() -> [String: Int] {
        claudeCodeCwds().reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    /// Normalized cwds of all live `claude` processes, via one `pgrep` + one batched `lsof`.
    /// `lsof` costs ~0.3s per invocation, so querying every pid in a single call (instead of one
    /// call per pid) is what keeps the collector cycle short.
    private func claudeCodeCwds() -> [String] {
        let pids = claudeCodePIDs()
        guard !pids.isEmpty else { return [] }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-a", "-p", pids.map(String.init).joined(separator: ","), "-d", "cwd", "-Fn"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [] }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        proc.waitUntilExit()

        return output.split(separator: "\n")
            .filter { $0.hasPrefix("n") }
            .map { Self.normalizedPath(String($0.dropFirst())) }
    }

    private func claudeCodePIDs() -> [Int32] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        proc.arguments = ["-ix", "claude"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [] }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        proc.waitUntilExit()

        let selfPID = ProcessInfo.processInfo.processIdentifier
        return output.split(separator: "\n").compactMap { line in
            guard let pid = Int32(line.trimmingCharacters(in: .whitespacesAndNewlines)),
                  pid != selfPID else { return nil }
            return pid
        }
    }

    static func normalizedPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let normalized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        return normalized == "/" ? normalized : normalized.trimmingTrailingSlashes()
    }
}

/// Determines session liveness using provider-appropriate strategies:
/// - Codex: lsof open-handle check (codex keeps rollout files open)
/// - Claude Code: mtime recency check (claude closes transcript between writes)
/// - Fallback: mtime recency for unrecognized providers or when lsof fails
public struct LsofLivenessFilter: LivenessFilter {
    private let now: () -> Date
    private let openCodexRollouts: () -> Set<String>
    private let claudeProcessCounts: () -> [String: Int]
    /// How long a CC working session stays "alive" after its last file write (seconds).
    private let ccActiveStaleAfter: TimeInterval
    /// How long a CC session stays "alive" after its last file write (seconds).
    private let ccStaleAfter: TimeInterval
    /// Fallback staleness for Codex sessions when lsof fails (seconds).
    private let fallbackStaleAfter: TimeInterval

    public init(
        checker: ProcessChecker = LsofProcessChecker(),
        now: @escaping () -> Date = Date.init,
        ccActiveStaleAfter: TimeInterval = 60,
        ccStaleAfter: TimeInterval = 300,
        fallbackStaleAfter: TimeInterval = 300,
        openCodexRollouts: (() -> Set<String>)? = nil,
        claudeProcessCounts: (() -> [String: Int])? = nil
    ) {
        self.now = now
        self.ccActiveStaleAfter = ccActiveStaleAfter
        self.ccStaleAfter = ccStaleAfter
        self.fallbackStaleAfter = fallbackStaleAfter
        self.openCodexRollouts = openCodexRollouts ?? checker.openCodexRolloutPaths
        self.claudeProcessCounts = claudeProcessCounts ?? checker.claudeCodeProcessCounts
    }

    public func aliveSessions(from sessions: [RawSession]) -> [RawSession] {
        let currentTime = now()
        var claudeCounts: [String: Int]?
        func claudeCount(_ workspace: String) -> Int {
            let path = Self.normalizedWorkspacePath(workspace)
            guard !path.isEmpty else { return 0 }
            if claudeCounts == nil { claudeCounts = claudeProcessCounts() }
            return claudeCounts?[path] ?? 0
        }
        let ccWorkingIDs = liveClaudeCodeWorkingSessionIDs(from: sessions, now: currentTime, claudeCount: claudeCount)
        var openRollouts: Set<String>?
        return sessions.filter { session in
            isAlive(session: session, now: currentTime, ccWorkingIDs: ccWorkingIDs,
                    openRollouts: &openRollouts, claudeCount: claudeCount)
        }
    }

    private func isAlive(
        session: RawSession, now: Date, ccWorkingIDs: Set<String>, openRollouts: inout Set<String>?,
        claudeCount: (String) -> Int
    ) -> Bool {
        // Event-backed sources own their pruning policy and already encode whether a session is
        // current. Trust them without applying file-handle/mtime heuristics meant for transcripts.
        if session.isEventSignal {
            return true
        }

        switch session.provider {
        case "claude-code":
            if session.status == .working {
                return ccWorkingIDs.contains(session.id)
            }
            if session.status == .needsInput, now.timeIntervalSince(session.updatedAt) > ccStaleAfter,
               claudeCount(session.workspacePath) > 0 {
                return true
            }

            return now.timeIntervalSince(session.updatedAt) <= ccStaleAfter

        case "codex":
            // A recent rollout already passes the mtime fallback, so it needs no process check.
            if now.timeIntervalSince(session.updatedAt) <= fallbackStaleAfter { return true }
            if openRollouts == nil { openRollouts = openCodexRollouts() }
            return openRollouts?.contains(session.fileURL.standardizedFileURL.path) == true
        default:
            return now.timeIntervalSince(session.updatedAt) <= fallbackStaleAfter
        }
    }

    private func liveClaudeCodeWorkingSessionIDs(
        from sessions: [RawSession], now: Date, claudeCount: (String) -> Int
    ) -> Set<String> {
        var liveIDs: Set<String> = []
        let workingSessions = sessions.filter { !$0.isEventSignal && $0.provider == "claude-code" && $0.status == .working }
        let byWorkspace = Dictionary(grouping: workingSessions, by: { Self.normalizedWorkspacePath($0.workspacePath) })

        for (workspace, sessions) in byWorkspace {
            let sorted = sessions.sorted { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt {
                    return lhs.id < rhs.id
                }
                return lhs.updatedAt > rhs.updatedAt
            }
            let recent = sorted.filter { now.timeIntervalSince($0.updatedAt) <= ccActiveStaleAfter }
            liveIDs.formUnion(recent.map(\.id))

            let stale = sorted.filter { now.timeIntervalSince($0.updatedAt) > ccActiveStaleAfter }
            guard !stale.isEmpty else { continue }
            let eventBackedIDs = Set(sessions.filter {
                $0.provider == "claude-code" && $0.isEventSignal
                    && Self.normalizedWorkspacePath($0.workspacePath) == workspace && $0.status == .working
            }.map(\.id))
            let processCount = claudeCount(workspace)
            let remainingSlots = max(0, processCount - Set(recent.map(\.id)).union(eventBackedIDs).count)
            guard remainingSlots > 0 else { continue }

            liveIDs.formUnion(stale.filter { !eventBackedIDs.contains($0.id) }.prefix(remainingSlots).map(\.id))
        }

        return liveIDs
    }

    private static func normalizedWorkspacePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let normalized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        return normalized == "/" ? normalized : normalized.trimmingTrailingSlashes()
    }
}

private extension String {
    func trimmingTrailingSlashes() -> String {
        var value = self
        while value.count > 1, value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }
}
