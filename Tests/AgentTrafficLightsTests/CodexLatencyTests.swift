import AgentTrafficLightsCore
import XCTest
@testable import AgentTrafficLights

@MainActor
final class CodexLatencyTests: XCTestCase {
    // Run with AGENT_LIGHT_LATENCY_COLLECTOR pointing to a built AgentStatusCollector.
    func testCodexRolloutToAppLatency() async throws {
        let parentEnvironment = ProcessInfo.processInfo.environment
        guard let binary = parentEnvironment["AGENT_LIGHT_LATENCY_COLLECTOR"] else {
            throw XCTSkip("Set AGENT_LIGHT_LATENCY_COLLECTOR to run the process-level scenario")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sessions = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("status.json").path
        let rollout = sessions.appendingPathComponent("rollout-test.jsonl")
        try write(["type": "session_meta", "payload": ["id": "demo", "cwd": "/tmp/demo", "thread_source": "user"]], to: rollout)
        try write(event("task_complete", turn: "prior"), to: rollout)
        // Exercise the liveness batch on a realistic set of older, closed sessions.
        for i in 0..<12 {
            let old = sessions.appendingPathComponent("rollout-old-\(i).jsonl")
            try write(["type": "session_meta", "payload": ["id": "old-\(i)", "cwd": "/tmp/demo", "thread_source": "user"]], to: old)
            try write(event("task_complete", turn: "old"), to: old)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-900)], ofItemAtPath: old.path)
        }
        let collector = Process()
        collector.executableURL = URL(fileURLWithPath: binary)
        var environment = parentEnvironment
        environment["CODEX_HOME"] = root.path
        environment["CLAUDE_CONFIG_DIR"] = root.appendingPathComponent("claude").path
        for name in ["CODEX", "CLAUDE", "COPILOT"] {
            environment["AGENT_LIGHT_\(name)_HOOKS_DIR"] = root.appendingPathComponent(name).path
        }
        environment["AGENT_TRAFFIC_LIGHTS_STATUS_PATH"] = path
        environment["AGENT_TRAFFIC_LIGHTS_PARENT_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        environment.removeValue(forKey: "AGENT_TRAFFIC_LIGHTS_INTERVAL")
        collector.environment = environment
        let hook = root.appendingPathComponent("CODEX/demo.json")
        try FileManager.default.createDirectory(at: hook.deletingLastPathComponent(), withIntermediateDirectories: true)
        let watcher = StatusFileWatcher()
        let store = StatusStore()
        var lastStatus = AgentStatus.unknown
        var transitions: [AgentStatus] = []
        var match: (status: AgentStatus, time: ContinuousClock.Instant, expectation: XCTestExpectation)?
        var measurements: [AgentStatus: [Double]] = [:]
        watcher.start(path: path) { path, _ in
            guard store.reload(from: path) else { return }
            let status = store.aggregateStatus
            if status != lastStatus {
                transitions.append(status)
                lastStatus = status
            }
            guard let pending = match, status == pending.status else { return }
            let elapsed = pending.time.duration(to: .now).components
            measurements[status, default: []].append(Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
            match = nil
            pending.expectation.fulfill()
        }
        defer { watcher.stop() }
        let initial = expectation(description: "collector ready")
        match = (.idle, .now, initial)
        try collector.run()
        defer { if collector.isRunning { collector.terminate(); collector.waitUntilExit() } }
        guard await XCTWaiter().fulfillment(of: [initial], timeout: 8) == .completed else {
            let sessions = store.snapshot?.sessions.map { "\($0.provider):\($0.id == "demo" ? "fixture" : "other"):\($0.status)" }
            return XCTFail("Collector didn't publish an initial idle snapshot: \(store.message), \(sessions ?? [])")
        }
        measurements.removeAll()
        transitions.removeAll()

        let rounds = Int(parentEnvironment["AGENT_LIGHT_LATENCY_ROUNDS"] ?? "") ?? 5
        for i in 0..<rounds {
            let turn = "t\(i)"
            let call = "q\(i)"
            let question: [String: Any] = ["type": "AgentMessage", "id": call, "delivery": "async", "questions": [["question": "Ready?"]]]
            let key = "[\"request_user_input_async\",\"\(call)\",0]"
            let reply = try JSONSerialization.data(withJSONObject: [["questionItemId": key, "answer": "Yes"]])
            let answer: [String: Any] = ["type": "UserMessage", "content": [[
                "text": "<send_user_message_question_reply>\(String(decoding: reply, as: UTF8.self))</send_user_message_question_reply>"
            ]]]
            let before = transitions.count
            let cases: [(String, AgentStatus, [String: Any])] = [
                ("start", .working, event("task_started", turn: turn)),
                ("question", .needsInput, itemEvent(question, turn: turn)),
                ("answer", .working, itemEvent(answer, turn: turn)),
                ("finish", .idle, event("task_complete", turn: turn))
            ]
            for (index, step) in cases.enumerated() {
                // Vary the event's offset from the previous collector tick.
                try await Task.sleep(for: .milliseconds(65 + ((i * 269 + index * 131) % 875)))
                let arrived = expectation(description: step.0)
                match = (step.1, .now, arrived)
                try write(step.2, to: rollout)
                guard await XCTWaiter().fulfillment(of: [arrived], timeout: 5) == .completed else {
                    return XCTFail("No \(step.0) transition; latest state: \(store.aggregateStatus), \(store.message)")
                }
                if let sample = measurements[step.1]?.last {
                    print("CODEX_LATENCY \(step.0) \(String(format: "%.3f", sample))")
                    XCTAssertLessThanOrEqual(sample, 1.5, "\(step.0) exceeded the latency budget")
                }
                if index == 0 {
                    let signal = CodexHookEventState(sessionId: "demo", status: .needsInput,
                        detail: "unconfirmed approval", workspacePath: "/tmp/demo",
                        transcriptPath: rollout.path, updatedAt: Date(), turnId: turn)
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .millisecondsSince1970
                    try encoder.encode(signal).write(to: hook, options: .atomic)
                    try write(["type": "response_item", "payload": ["type": "function_call", "name": "exec_command",
                        "arguments": "{\"sandbox_permissions\":\"require_escalated\"}"]], to: rollout)
                    let first = store.snapshot?.updatedAt
                    for _ in 0..<150 where store.snapshot?.updatedAt == first {
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    XCTAssertNotEqual(store.snapshot?.updatedAt, first, "Unconfirmed approval must pass through a collector cycle")
                    XCTAssertEqual(store.aggregateStatus, .working, "Unconfirmed approval must not turn the light yellow")
                    try FileManager.default.removeItem(at: hook)
                }
            }
            XCTAssertEqual(Array(transitions.dropFirst(before)), [.working, .needsInput, .working, .idle])
        }
    }

    private func event(_ type: String, turn: String) -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return ["type": "event_msg", "timestamp": formatter.string(from: Date()), "payload": ["type": type, "turn_id": turn]]
    }

    private func itemEvent(_ item: [String: Any], turn: String) -> [String: Any] {
        var result = event("item_completed", turn: turn)
        result["payload"] = ["type": "item_completed", "turn_id": turn, "item": item]
        return result
    }

    private func write(_ object: [String: Any], to file: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object) + Data([10])
        guard FileManager.default.fileExists(atPath: file.path) else {
            try data.write(to: file)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}
