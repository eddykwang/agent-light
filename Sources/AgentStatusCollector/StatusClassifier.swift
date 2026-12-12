import Foundation
import AgentTrafficLightsCore

public enum StatusClassifier {
    /// Classifies a Claude Code session from its most-recent transcript objects.
    /// Field names confirmed by Phase 0 spike (2026-06-06).
    /// Note: needsInput is NOT classifiable from CC transcripts (requires hooks).
    public static func classifyClaudeCode(objects: [[String: Any]]) -> (AgentStatus, String) {
        guard !objects.isEmpty else { return (.unknown, "No transcript entries") }

        // Ignore trailing metadata entries such as permission-mode and hook attachments.
        let lastTurnType = objects.reversed().compactMap { obj -> String? in
            guard let type = obj["type"] as? String else { return nil }
            return ["user", "assistant", "last-prompt"].contains(type) ? type : nil
        }.first

        if lastTurnType == "last-prompt" {
            return (.idle, "Last Claude Code turn completed")
        }

        // Find the last assistant entry to check stop_reason
        let lastAssistant = objects.reversed().first(where: { ($0["type"] as? String) == "assistant" })

        // If the latest turn entry is a user message, the model is mid-turn.
        if lastTurnType == "user" {
            return (.working, "Claude Code is working")
        }

        if let assistant = lastAssistant,
           let message = assistant["message"] as? [String: Any] {
            let stopReason = message["stop_reason"] as? String ?? ""
            switch stopReason {
            case "tool_use":
                return (.working, "Claude Code is working")
            case "end_turn", "stop_sequence":
                return (.idle, "Last Claude Code turn completed")
            case "max_tokens":
                // Model hit the context window limit mid-output; treat as still working
                // (session may need continuation, not a terminal state).
                return (.working, "Claude Code is working")
            default:
                break
            }
        }

        return (.unknown, "Claude Code: unrecognized state")
    }
}

extension StatusClassifier {
    public static func classifyCodex(objects: [[String: Any]]) -> (AgentStatus, String) {
        if pendingCodexQuestion(in: objects) != nil {
            return (.needsInput, "Codex is waiting for your input")
        }
        guard let event = objects.reversed().lazy.compactMap(CodexRolloutEvent.init).first else {
            return (.unknown, objects.isEmpty ? "No rollout entries" : "Codex: no lifecycle event found")
        }
        return (event.status, event.detail)
    }

    static func pendingCodexQuestion(in objects: [[String: Any]]) -> (turnID: String, date: Date?)? {
        var answered: [String: Set<Int>] = [:]
        for object in objects.reversed() {
            // Only cards in the current running turn count; a finished or interrupted turn
            // must not leave the light yellow if the client dismissed its card.
            if CodexRolloutEvent(object) != nil { break }
            guard object["type"] as? String == "event_msg",
                  let payload = object["payload"] as? [String: Any],
                  payload["type"] as? String == "item_completed",
                  let item = payload["item"] as? [String: Any] else { continue }
            switch item["type"] as? String {
            case "UserMessage":
                for part in item["content"] as? [[String: Any]] ?? [] {
                    guard let text = part["text"] as? String else { continue }
                    for (id, index) in codexQuestionReplies(text) { answered[id, default: []].insert(index) }
                }
            case "AgentMessage":
                guard item["delivery"] as? String == "async",
                      let id = item["id"] as? String, !id.isEmpty,
                      let questions = item["questions"] as? [[String: Any]], !questions.isEmpty,
                      let turnID = payload["turn_id"] as? String, !turnID.isEmpty,
                      questions.indices.contains(where: { answered[id]?.contains($0) != true }) else { continue }
                return (turnID, CodexRolloutEvent.timestamp(in: object))
            default: continue
            }
        }
        return nil
    }

    private static func codexQuestionReplies(_ text: String) -> [(String, Int)] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = "<send_user_message_question_reply>"
        let end = "</send_user_message_question_reply>"
        guard trimmed.hasPrefix(start), trimmed.hasSuffix(end),
              let json = try? JSONSerialization.jsonObject(with: Data(trimmed.dropFirst(start.count).dropLast(end.count).utf8)) else {
            return []
        }
        let replies = (json as? [[String: Any]]) ?? (json as? [String: Any]).map { [$0] } ?? []
        return replies.compactMap {
            guard let key = $0["questionItemId"] as? String,
                  let parts = (try? JSONSerialization.jsonObject(with: Data(key.utf8))) as? [Any],
                  parts.count == 3, parts[0] as? String == "request_user_input_async",
                  let id = parts[1] as? String, let index = parts[2] as? Int else { return nil }
            return (id, index)
        }
    }
}

struct CodexRolloutEvent {
    let status: AgentStatus
    let detail: String
    let turnID: String?
    let date: Date?
    let completedAt: Date?

    init?(_ object: [String: Any]) {
        guard object["type"] as? String == "event_msg",
              let payload = object["payload"] as? [String: Any],
              let type = payload["type"] as? String else { return nil }
        let isSuccess: Bool
        switch type {
        case "task_started", "turn_started":
            status = .working
            detail = "Codex is working"
            isSuccess = false
        case "task_complete", "turn_complete":
            let failed = payload["error"] is [String: Any]
            status = failed ? .failed : .idle
            detail = failed ? "Codex turn failed" : "Last Codex turn completed"
            isSuccess = !failed
        case "turn_aborted":
            status = .idle
            detail = "Codex turn was interrupted"
            isSuccess = false
        default:
            return nil
        }

        turnID = payload["turn_id"] as? String
        let timestamp = Self.timestamp(in: object)
        let completionTime = (payload["completed_at"] as? Double).flatMap {
            $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil
        }
        date = timestamp ?? completionTime
        completedAt = isSuccess ? timestamp ?? completionTime : nil
    }

    static func timestamp(in object: [String: Any]) -> Date? {
        (object["timestamp"] as? String).flatMap {
            (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0))
                ?? (try? Date.ISO8601FormatStyle().parse($0))
        }
    }
}
