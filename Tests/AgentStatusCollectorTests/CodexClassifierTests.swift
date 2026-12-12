import XCTest
import AgentTrafficLightsCore
@testable import AgentStatusCollector

final class CodexClassifierTests: XCTestCase {
    func testOnlyStructuredAsyncCardsInTheActiveTurnLightYellow() {
        let started: [String: Any] = ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]]
        func item(_ fields: [String: Any]) -> [String: Any] {
            ["type": "event_msg", "payload": ["type": "item_completed", "turn_id": "t1", "item": fields]]
        }
        let card = item(["type": "AgentMessage", "id": "q", "delivery": "async", "questions": [["title": "Test?"]]])
        let plainText = item(["type": "AgentMessage", "id": "q2", "content": [["type": "text", "text": "Test?"]]])
        let finished: [String: Any] = ["type": "event_msg", "payload": ["type": "task_complete", "turn_id": "t1"]]
        XCTAssertEqual(StatusClassifier.classifyCodex(objects: [started, plainText]).0, .working)
        XCTAssertEqual(StatusClassifier.classifyCodex(objects: [started, card]).0, .needsInput)
        XCTAssertEqual(StatusClassifier.classifyCodex(objects: [started, card, finished]).0, .idle)
    }

    func testOnlyTerminalOutcomeTurnsCodexRed() {
        let started: [String: Any] = ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]]
        let retry: [String: Any] = ["type": "event_msg", "payload": ["type": "stream_error", "will_retry": true]]
        let failedTool: [String: Any] = ["type": "event_msg", "payload": ["type": "exec_command_end", "exit_code": 1]]
        let failed: [String: Any] = ["type": "event_msg", "payload": [
            "type": "task_complete", "turn_id": "t1", "completed_at": 123,
            "error": ["message": "private-error-canary", "codex_error_info": "usage_limit_exceeded"]
        ]]
        XCTAssertEqual(StatusClassifier.classifyCodex(objects: [started, retry, failedTool]).0, .working)
        let event = CodexRolloutEvent(failed)
        XCTAssertEqual(event?.status, .failed)
        XCTAssertNil(event?.completedAt)
        XCTAssertEqual(event?.detail, "Codex turn failed")
        XCTAssertEqual(StatusClassifier.classifyCodex(objects: [started, failed, started]).0, .working)
    }

    func testLifecycleTailClassifiesAsIdle() {
        let objects: [[String: Any]] = [
            ["type": "session_meta", "payload": ["id": "abc", "cwd": "/tmp/proj", "thread_source": "user"]],
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            ["type": "event_msg", "payload": ["type": "agent_message", "message": "working"]],
            ["type": "event_msg", "payload": ["type": "task_complete", "turn_id": "t1"]]
        ]
        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .idle)
    }

    func testEmptyReturnsUnknown() {
        let (status, _) = StatusClassifier.classifyCodex(objects: [])
        XCTAssertEqual(status, .unknown)
    }

    func testTaskStartedIsWorking() {
        let objects: [[String: Any]] = [
            ["type": "session_meta", "payload": ["id": "abc", "cwd": "/tmp/proj", "thread_source": "user"]],
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]]
        ]
        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .working)
    }

    func testTaskCompleteIsIdle() {
        let objects: [[String: Any]] = [
            ["type": "session_meta", "payload": ["id": "abc", "cwd": "/tmp/proj", "thread_source": "user"]],
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            ["type": "event_msg", "payload": ["type": "task_complete", "turn_id": "t1"]]
        ]
        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .idle)
    }

    func testTurnAbortedIsIdle() {
        let objects: [[String: Any]] = [
            ["type": "session_meta", "payload": ["id": "abc", "cwd": "/tmp/proj", "thread_source": "user"]],
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            ["type": "event_msg", "payload": ["type": "turn_aborted", "reason": "interrupted"]]
        ]
        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .idle)
    }

    func testPendingEscalatedFunctionCallDoesNotOverrideWorking() {
        let objects: [[String: Any]] = [
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            [
                "type": "response_item",
                "payload": [
                    "type": "function_call",
                    "name": "exec_command",
                    "call_id": "call_approval",
                    "arguments": #"{"cmd":"swift test","sandbox_permissions":"require_escalated","justification":"Allow this command?"}"#
                ]
            ]
        ]

        let (status, detail) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .working)
        XCTAssertEqual(detail, "Codex is working")
    }

    func testEscalatedFunctionCallOutputLeavesLifecycleStateWorking() {
        let objects: [[String: Any]] = [
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            [
                "type": "response_item",
                "payload": [
                    "type": "function_call",
                    "name": "exec_command",
                    "call_id": "call_approval",
                    "arguments": #"{"cmd":"swift test","sandbox_permissions":"require_escalated","justification":"Allow this command?"}"#
                ]
            ],
            [
                "type": "response_item",
                "payload": [
                    "type": "function_call_output",
                    "call_id": "call_approval",
                    "output": "approved"
                ]
            ]
        ]

        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .working)
    }

    func testTaskCompleteWinsOverEscalatedFunctionCall() {
        let objects: [[String: Any]] = [
            ["type": "event_msg", "payload": ["type": "task_started", "turn_id": "t1"]],
            [
                "type": "response_item",
                "payload": [
                    "type": "function_call",
                    "name": "exec_command",
                    "call_id": "call_approval",
                    "arguments": #"{"cmd":"swift test","sandbox_permissions":"require_escalated","justification":"Allow this command?"}"#
                ]
            ],
            ["type": "event_msg", "payload": ["type": "task_complete", "turn_id": "t1"]]
        ]

        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .idle)
    }

    func testNonLifecycleEventsDoNotChangeState() {
        // token_count and agent_message between task_started and task_complete
        let objects: [[String: Any]] = [
            ["type": "event_msg", "payload": ["type": "task_started"]],
            ["type": "event_msg", "payload": ["type": "agent_message", "text": "thinking"]],
            ["type": "event_msg", "payload": ["type": "token_count", "count": 100]]
        ]
        let (status, _) = StatusClassifier.classifyCodex(objects: objects)
        XCTAssertEqual(status, .working)
    }
}
