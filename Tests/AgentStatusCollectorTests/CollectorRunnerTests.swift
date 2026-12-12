import XCTest
import AgentTrafficLightsCore
@testable import AgentStatusCollector

final class CollectorRunnerTests: XCTestCase {
    func testUnreadableSourceIsNotReportedAsIdle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("status.json")
        let runner = CollectorRunner(sources: [UnavailableSource(), StubSource(sessions: [])],
                                     liveness: AllAliveLiveness(), writer: StatusFileWriter(), statusPath: file.path)
        try runner.runOnce()
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(StatusSnapshot.self, from: Data(contentsOf: file))
        XCTAssertEqual(snapshot.unavailableProviders, ["Test provider"])
        XCTAssertEqual(snapshot.aggregateStatus, .unknown)
    }
    func testCodexRolloutWinsSameTurnAndRecoversWithoutWaitingForHookGrace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let rollouts = root.appendingPathComponent("rollouts")
        let hooks = root.appendingPathComponent("hooks")
        try FileManager.default.createDirectory(at: rollouts, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let output = root.appendingPathComponent("status.json")
        let rollout = rollouts.appendingPathComponent("rollout.jsonl")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let source = CodexRolloutSource(sessionsRoot: rollouts.path, now: { now })
        let runner = CollectorRunner(
            sources: [CodexHookSource(eventsRoot: hooks.path, now: { now }), source],
            liveness: AllAliveLiveness(), writer: StatusFileWriter(), statusPath: output.path,
            now: { now }
        )
        let hookFile = hooks.appendingPathComponent("root.json")
        let stop = CodexHookEventState(
            sessionId: "root", status: .idle, detail: "Hook Stop", workspacePath: "/tmp/demo",
            transcriptPath: nil, updatedAt: now, completedAt: now, turnId: "turn-1", completedTurnId: "turn-1"
        )
        try encoder.encode(stop).write(to: hookFile)

        var lines = [
            #"{"type":"session_meta","payload":{"id":"root","cwd":"/tmp/demo","thread_source":"user"}}"#,
            #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"turn-1"}}"#,
        ]
        func snapshot() throws -> StatusSnapshot {
            try lines.joined(separator: "\n").write(to: rollout, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: rollout.path)
            try runner.runOnce()
            return try decoder.decode(StatusSnapshot.self, from: Data(contentsOf: output))
        }

        XCTAssertNil(try snapshot().sessions.first?.completedAt, "Stop arrives before the final outcome")
        lines.append(#"{"timestamp":"2027-01-15T08:00:00.100Z","ordinal":4,"type":"event_msg","payload":{"type":"task_complete","turn_id":"turn-1","root_turn_id":"turn-1","completed_at":1800000000,"error":{"message":"private-canary","codex_error_info":"other"}}}"#)
        let failed = try snapshot()
        XCTAssertEqual(failed.aggregateStatus, .failed)
        XCTAssertNil(failed.sessions.first?.completedAt)
        XCTAssertFalse(try String(contentsOf: output, encoding: .utf8).contains("private-canary"))

        let approval = CodexHookEventState(
            sessionId: "root", status: .needsInput, detail: "Hook approval", workspacePath: "/tmp/demo",
            transcriptPath: nil, updatedAt: now.addingTimeInterval(0.5), turnId: "turn-2"
        )
        try encoder.encode(approval).write(to: hookFile)
        runner.codexRuntimeStatus = { _ in ["root": .waitingOnApproval] }
        XCTAssertEqual(try snapshot().aggregateStatus, .needsInput, "An older failure cannot mask a new prompt")
        runner.codexRuntimeStatus = { _ in [:] }
        lines.append(#"{"timestamp":"2027-01-15T08:00:00.600Z","type":"event_msg","payload":{"type":"task_started","turn_id":"turn-2"}}"#)
        lines.append(#"{"timestamp":"2027-01-15T08:00:00.700Z","type":"event_msg","payload":{"type":"item_completed","turn_id":"turn-2","item":{"type":"AgentMessage","id":"call_card","delivery":"async","questions":[{"title":"private-question-canary"},{"title":"Second question"}]}}}"#)
        lines.append(#"{"type":"response_item","payload":{"type":"function_call_output","call_id":"call_card","output":"{\"accepted\":true}"}}"#)
        let laterWork = CodexHookEventState(sessionId: "root", status: .working, detail: "Codex is working",
            workspacePath: "/tmp/demo", transcriptPath: nil, updatedAt: now.addingTimeInterval(0.8), turnId: "turn-2")
        try encoder.encode(laterWork).write(to: hookFile)
        XCTAssertEqual(try snapshot().aggregateStatus, .needsInput)
        XCTAssertFalse(try String(contentsOf: output, encoding: .utf8).contains("private-question-canary"))
        func appendReply(_ index: Int) throws {
            let replies = [["questionItemId": "[\"request_user_input_async\",\"call_card\",\(index)]", "answer": "private-answer-canary"]]
            let reply = "<send_user_message_question_reply>\(String(decoding: try JSONSerialization.data(withJSONObject: replies), as: UTF8.self))</send_user_message_question_reply>"
            let item: [String: Any] = ["type": "UserMessage", "content": [["type": "text", "text": reply]]]
            let payload: [String: Any] = ["type": "item_completed", "turn_id": "turn-2", "item": item]
            lines.append(String(decoding: try JSONSerialization.data(withJSONObject: ["type": "event_msg", "payload": payload]), as: UTF8.self))
        }
        try appendReply(0)
        XCTAssertEqual(try snapshot().aggregateStatus, .needsInput, "A partial response leaves the other question pending")
        try appendReply(1)
        XCTAssertEqual(try snapshot().aggregateStatus, .working)
        XCTAssertFalse(try String(contentsOf: output, encoding: .utf8).contains("private-answer-canary"))
        try encoder.encode(stop).write(to: hookFile)

        lines.append(#"{"timestamp":"2027-01-15T08:00:01.250Z","type":"event_msg","payload":{"type":"turn_started","turn_id":"turn-2"}}"#)
        XCTAssertEqual(try snapshot().aggregateStatus, .working)
        lines.append(#"{"type":"event_msg","payload":{"type":"turn_aborted","turn_id":"turn-2","completed_at":1800000002,"reason":"interrupted"}}"#)
        let interrupted = try snapshot()
        XCTAssertEqual(interrupted.aggregateStatus, .idle)
        XCTAssertNil(interrupted.sessions.first?.completedAt)

        lines.append(#"{"type":"event_msg","payload":{"type":"task_complete","turn_id":"turn-3","completed_at":1800000003}}"#)
        let completed = try snapshot()
        XCTAssertEqual(completed.aggregateStatus, .idle)
        XCTAssertEqual(completed.sessions.first?.completedAt, now.addingTimeInterval(3))
        XCTAssertEqual(completed.sessions.first?.usesCompletionMarker, true)
    }

    func testRunOnceWritesSessionsFromSources() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let raw = RawSession(id: "s1", provider: "codex", projectName: "p", workspacePath: "/tmp/p",
                             threadURL: nil, fileURL: URL(fileURLWithPath: "/tmp/p.jsonl"), status: .working, detail: "d",
                             updatedAt: Date(timeIntervalSince1970: 5))
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [raw])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 5) }
        )
        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.map(\.id), ["s1"])
    }

    func testRunOnceKeepsFirstSourceWhenSessionIDsOverlap() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let hook = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                              workspacePath: "/tmp/p", threadURL: nil,
                              fileURL: URL(fileURLWithPath: "/tmp/hook.json"),
                              status: .needsInput, detail: "Hook state",
                              updatedAt: Date(timeIntervalSince1970: 10), isEventSignal: true)
        let transcript = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                    workspacePath: "/tmp/p", threadURL: nil,
                                    fileURL: URL(fileURLWithPath: "/tmp/transcript.jsonl"),
                                    status: .working, detail: "Transcript state",
                                    updatedAt: Date(timeIntervalSince1970: 9))
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [hook]), StubSource(sessions: [transcript])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 10) }
        )

        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.count, 1)
        XCTAssertEqual(decoded.sessions.first?.status, .needsInput)
        XCTAssertEqual(decoded.sessions.first?.detail, "Hook state")
    }

    func testFresherTranscriptOverridesStaleHookState() throws {
        // If the hook source has gone stale (clearly older than the transcript), the transcript
        // takes over so a dead hook file can't mask the live transcript state.
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let staleHook = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                   workspacePath: "/tmp/p", threadURL: nil,
                                   fileURL: URL(fileURLWithPath: "/tmp/hook.json"),
                                   status: .idle, detail: "Stale hook idle",
                                   updatedAt: Date(timeIntervalSince1970: 5), isEventSignal: true)
        let freshTranscript = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                         workspacePath: "/tmp/p", threadURL: nil,
                                         fileURL: URL(fileURLWithPath: "/tmp/transcript.jsonl"),
                                         status: .working, detail: "Fresh transcript working",
                                         updatedAt: Date(timeIntervalSince1970: 200))
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [staleHook]), StubSource(sessions: [freshTranscript])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 200) }
        )

        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.count, 1)
        XCTAssertEqual(decoded.sessions.first?.status, .working)
        XCTAssertEqual(decoded.sessions.first?.detail, "Fresh transcript working")
    }

    func testMergePreservesHookCompletedAtWhenTranscriptWinsStatus() throws {
        // When the hook has gone stale and the transcript wins the status field, the hook's
        // completedAt must still survive the merge so the app can fire the completion notification.
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let stopAt = Date(timeIntervalSince1970: 9)
        let hook = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                              workspacePath: "/tmp/p", threadURL: nil,
                              fileURL: URL(fileURLWithPath: "/tmp/hook.json"),
                              status: .idle, detail: "Hook stop",
                              updatedAt: stopAt, isEventSignal: true, completedAt: stopAt)
        let transcript = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                    workspacePath: "/tmp/p", threadURL: nil,
                                    fileURL: URL(fileURLWithPath: "/tmp/transcript.jsonl"),
                                    status: .idle, detail: "Transcript idle",
                                    updatedAt: Date(timeIntervalSince1970: 200), completedAt: nil)
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [hook]), StubSource(sessions: [transcript])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 200) }
        )

        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.count, 1)
        XCTAssertEqual(decoded.sessions.first?.detail, "Transcript idle")
        XCTAssertEqual(decoded.sessions.first?.completedAt, stopAt)
    }

    func testTranscriptWorkingDoesNotMaskNearbyHookNeedsInput() throws {
        // Race: the transcript mtime advances a hair past the permission hook event.
        // The transcript source cannot represent needsInput, so a marginally-newer
        // "working" must NOT override a fresh hook "needsInput".
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let hook = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                              workspacePath: "/tmp/p", threadURL: nil,
                              fileURL: URL(fileURLWithPath: "/tmp/hook.json"),
                              status: .needsInput, detail: "Hook needs input",
                              updatedAt: Date(timeIntervalSince1970: 9), isEventSignal: true)
        let transcript = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                    workspacePath: "/tmp/p", threadURL: nil,
                                    fileURL: URL(fileURLWithPath: "/tmp/transcript.jsonl"),
                                    status: .working, detail: "Transcript working",
                                    updatedAt: Date(timeIntervalSince1970: 10))
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [hook]), StubSource(sessions: [transcript])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 10) }
        )

        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.count, 1)
        XCTAssertEqual(decoded.sessions.first?.status, .needsInput)
    }

    func testClearlyNewerTranscriptOverridesStaleHookNeedsInput() throws {
        // Fallback must survive: if the permission was answered but the PostToolUse hook
        // was missed, the stale needsInput signal must give way once the transcript has
        // clearly moved on (well past the grace window).
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path

        let staleHook = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                   workspacePath: "/tmp/p", threadURL: nil,
                                   fileURL: URL(fileURLWithPath: "/tmp/hook.json"),
                                   status: .needsInput, detail: "Stale needs input",
                                   updatedAt: Date(timeIntervalSince1970: 5), isEventSignal: true)
        let freshTranscript = RawSession(id: "claude-code:s1", provider: "claude-code", projectName: "p",
                                         workspacePath: "/tmp/p", threadURL: nil,
                                         fileURL: URL(fileURLWithPath: "/tmp/transcript.jsonl"),
                                         status: .working, detail: "Fresh transcript working",
                                         updatedAt: Date(timeIntervalSince1970: 200))
        let runner = CollectorRunner(
            sources: [StubSource(sessions: [staleHook]), StubSource(sessions: [freshTranscript])],
            liveness: AllAliveLiveness(),
            writer: StatusFileWriter(),
            statusPath: path,
            now: { Date(timeIntervalSince1970: 200) }
        )

        try runner.runOnce()

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StatusSnapshot.self, from: data)
        XCTAssertEqual(decoded.sessions.count, 1)
        XCTAssertEqual(decoded.sessions.first?.status, .working)
    }
    func testCodexHooksWinWithinGraceAndNewerRolloutsRecoverStaleHooks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for delta in [1.0, 120.0] {
            let marker = Date(timeIntervalSince1970: 5)
            let hook = RawSession(id: "same-codex", provider: "codex", projectName: "p", workspacePath: "/tmp",
                threadURL: nil, fileURL: root, status: .needsInput, detail: "hook", updatedAt: Date(timeIntervalSince1970: 10),
                isEventSignal: true, completedAt: marker)
            let rollout = RawSession(id: "same-codex", provider: "codex", projectName: "p", workspacePath: "/tmp",
                threadURL: nil, fileURL: root, status: .working, detail: "rollout", updatedAt: Date(timeIntervalSince1970: 10 + delta))
            let path = root.appendingPathComponent("status.json")
            let runner = CollectorRunner(sources: [StubSource(sessions: [hook, rollout])], liveness: AllAliveLiveness(), writer: StatusFileWriter(), statusPath: path.path)
            try runner.runOnce()
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(StatusSnapshot.self, from: Data(contentsOf: path))
            XCTAssertEqual(snapshot.sessions.count, 1)
            XCTAssertEqual(snapshot.sessions.first?.status, delta < 60 ? .needsInput : .working)
            XCTAssertEqual(snapshot.sessions.first?.completedAt, marker)
        }
    }

}

private struct StubSource: SessionSource {
    let sessions: [RawSession]
    func currentSessions() throws -> [RawSession] { sessions }
}
private struct AllAliveLiveness: LivenessFilter {
    func aliveSessions(from sessions: [RawSession]) -> [RawSession] { sessions }
}
private struct UnavailableSource: SessionSource {
    var providerName: String { "Test provider" }
    func currentSessions() throws -> [RawSession] { throw CocoaError(.fileReadNoPermission) }
}
