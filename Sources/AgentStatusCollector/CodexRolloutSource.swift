import Foundation
import AgentTrafficLightsCore

public struct CodexRolloutSource: SessionSource {
    public var providerName: String { "Codex (rollouts)" }
    private let sessionsRoot: String
    private let reader = TranscriptReader()
    private let now: () -> Date
    private let candidateStaleAfter: TimeInterval
    private let openRollouts: () -> Set<String>
    private let cache = SourceCache()

    public init(
        sessionsRoot: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        now: @escaping () -> Date = Date.init,
        candidateStaleAfter: TimeInterval = 60 * 60,
        openRollouts: (() -> Set<String>)? = nil
    ) {
        self.sessionsRoot = sessionsRoot
            ?? AgentConfigurationPaths.codexHome(environment: environment).appendingPathComponent("sessions").path
        self.now = now
        self.candidateStaleAfter = candidateStaleAfter
        self.openRollouts = openRollouts ?? LsofProcessChecker().openCodexRolloutPaths
    }

    public func currentSessions() throws -> [RawSession] {
        let fm = FileManager.default
        let entries = try missingDirectoryIsEmpty { try fm.subpathsOfDirectory(atPath: sessionsRoot) }
        let currentTime = now()
        var openPaths: Set<String>?
        var sessions: [RawSession] = []
        for entry in entries where entry.hasSuffix(".jsonl") {
            let path = "\(sessionsRoot)/\(entry)"
            let fileURL = URL(fileURLWithPath: path)
            guard let signature = fileSignature(path: path, fm: fm),
                  let updatedAt = signature.modificationDate else { continue }
            if currentTime.timeIntervalSince(updatedAt) > candidateStaleAfter {
                if openPaths == nil {
                    openPaths = openRollouts()
                }
                guard openPaths?.contains(fileURL.standardizedFileURL.path) == true else { continue }
            }

            if let cached = cache.session(path: path, signature: signature) {
                sessions.append(cached)
                continue
            }

            // Read session_meta FIRST so we can apply the guardian filter before
            // loading the (potentially large) rest of the rollout file.
            guard let firstLine = try reader.firstObject(path: path),
                  (firstLine["type"] as? String) == "session_meta",
                  let payload = firstLine["payload"] as? [String: Any] else { continue }

            guard Self.isUserThread(payload) else { continue }

            // Only read the full rollout body for non-guardian sessions.
            let objects = try reader.lastObjects(
                path: path,
                limit: 100,
                extendingBackwardUntil: { CodexRolloutEvent($0) != nil }
            )
            guard !objects.isEmpty else { continue }

            let sessionId = payload["id"] as? String ?? (entry as NSString).lastPathComponent
            let cwd = payload["cwd"] as? String ?? ""
            let events = objects.reversed().lazy.compactMap(CodexRolloutEvent.init)
            let event = events.first
            let question = StatusClassifier.pendingCodexQuestion(in: objects)
            let completedAt = events.lazy.compactMap(\.completedAt).first ?? cache.completion(path: path)

            let session = RawSession(
                id: sessionId,
                provider: "codex",
                projectName: cwd.isEmpty ? "Codex" : (cwd as NSString).lastPathComponent,
                workspacePath: cwd.isEmpty ? sessionsRoot : cwd,
                threadURL: URL(string: "codex://threads/\(sessionId)"),
                fileURL: fileURL,
                status: question != nil ? .needsInput : event?.status ?? .unknown,
                detail: question != nil ? "Codex is waiting for your input" : event?.detail ?? "Codex: no lifecycle event found",
                updatedAt: updatedAt,
                completedAt: completedAt,
                codexTurnID: question?.turnID ?? event?.turnID,
                codexEventAt: question?.date ?? event?.date
            )
            cache.store(session, path: path, signature: signature)
            sessions.append(session)
        }
        return sessions
    }

    private func fileSignature(path: String, fm: FileManager) -> FileSignature? {
        guard let attributes = try? fm.attributesOfItem(atPath: path) else { return nil }
        return FileSignature(
            modificationDate: attributes[.modificationDate] as? Date,
            size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        )
    }

    private static func isUserThread(_ payload: [String: Any]) -> Bool {
        if let source = payload["source"] as? [String: Any],
           source["subagent"] != nil || source["guardian"] != nil {
            return false
        }

        if let threadSource = payload["thread_source"] as? String {
            return threadSource == "user" || threadSource == "chatgpt_handoff"
        }
        // Older CLI rollouts predate thread_source; only accept known root sources.
        return ["cli", "vscode", "exec", "appServer", "app_server"].contains(payload["source"] as? String ?? "")
    }
}

private struct FileSignature: Equatable {
    let modificationDate: Date?
    let size: UInt64
}

private final class SourceCache {
    private struct Entry {
        let signature: FileSignature
        let session: RawSession
    }

    private var entries: [String: Entry] = [:]

    func completion(path: String) -> Date? { entries[path]?.session.completedAt }

    func session(path: String, signature: FileSignature) -> RawSession? {
        guard let entry = entries[path], entry.signature == signature else {
            return nil
        }
        return entry.session
    }

    func store(_ session: RawSession, path: String, signature: FileSignature) {
        entries[path] = Entry(signature: signature, session: session)
    }
}
