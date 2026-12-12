import AgentTrafficLightsCore
import XCTest
@testable import AgentStatusCollector

final class CodexHookSourceTests: XCTestCase {
    func testReadsSignalWithRolloutIDButLeavesCompletionToRollout() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1000)
        let state = CodexHookEventState(sessionId: "root", status: .needsInput, detail: "Codex needs permission",
            workspacePath: "/tmp/project", transcriptPath: nil, updatedAt: now.addingTimeInterval(-3),
            completedAt: now.addingTimeInterval(-20), turnId: "turn-1")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        try encoder.encode(state).write(to: root.appendingPathComponent("root.json"))
        let sessions = try CodexHookSource(eventsRoot: root.path, now: { now }).currentSessions()
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?.id, "root")
        XCTAssertEqual(sessions.first?.provider, "codex")
        XCTAssertEqual(sessions.first?.status, .working)
        XCTAssertNil(sessions.first?.completedAt)
        XCTAssertEqual(sessions.first?.codexTurnID, "turn-1")
        XCTAssertEqual(sessions.first?.isEventSignal, true)
    }

    func testHooksAloneDoNotConfirmPermissionOrQuestions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = Date(timeIntervalSince1970: 1000)
        let source = CodexHookSource(eventsRoot: root.path, now: { now })
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        func publish(_ status: AgentStatus, _ detail: String) throws {
            let state = CodexHookEventState(sessionId: "root", status: status, detail: detail,
                                           workspacePath: "/tmp", transcriptPath: nil, updatedAt: now)
            try encoder.encode(state).write(to: root.appendingPathComponent("root.json"))
        }
        try publish(.needsInput, "Codex needs permission")
        XCTAssertEqual(try source.currentSessions().first?.status, .working)
        now.addTimeInterval(1)
        try publish(.working, "Codex is working")
        XCTAssertEqual(try source.currentSessions().first?.status, .working)
        try publish(.needsInput, "Codex needs permission")
        now.addTimeInterval(600)
        XCTAssertEqual(try source.currentSessions().first?.status, .working)
        try publish(.needsInput, "Codex needs input")
        XCTAssertEqual(try source.currentSessions().first?.status, .working)
    }

    func testMalformedOrphanAndExpiredTerminalSignalsAreRemovedOrIgnored() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 100000)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        for (name, updated, ended) in [("orphan", now.addingTimeInterval(-90000), nil),
                                        ("expired", now.addingTimeInterval(-61), now.addingTimeInterval(-61)),
                                        ("recent", now.addingTimeInterval(-30), now.addingTimeInterval(-30))] {
            let state = CodexHookEventState(sessionId: name, status: .idle, detail: "ended", workspacePath: "/tmp",
                transcriptPath: nil, updatedAt: updated, endedAt: ended)
            try encoder.encode(state).write(to: root.appendingPathComponent("\(name).json"))
        }
        try Data("bad json".utf8).write(to: root.appendingPathComponent("bad.json"))
        XCTAssertEqual(try CodexHookSource(eventsRoot: root.path, now: { now }).currentSessions().map(\.id), ["recent"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("expired.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("orphan.json").path))
    }
}
