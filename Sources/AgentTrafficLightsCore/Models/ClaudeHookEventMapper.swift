import Foundation

public enum ClaudeHookEventMapper {
    /// Maps a Claude Code hook payload to a session state.
    ///
    /// - Parameter notificationType: Matcher argument retained for older Claude versions.
    ///   Current versions also supply notification_type in the payload.
    public static func state(
        from input: [String: Any],
        notificationType: String? = nil,
        previous: ClaudeHookEventState? = nil,
        now: Date = Date()
    ) -> ClaudeHookEventState? {
        guard let sessionId = input["session_id"] as? String, !sessionId.isEmpty,
              let cwd = input["cwd"] as? String, !cwd.isEmpty,
              let eventName = input["hook_event_name"] as? String else {
            return nil
        }

        // SubagentStart describes a child spawned by the parent. Other child-scoped events
        // share session_id and must not overwrite the main conversation's status file.
        if let agentId = input["agent_id"] as? String, !agentId.isEmpty,
           eventName != "SubagentStart" {
            return nil
        }

        let previous = previous?.sessionId == sessionId ? previous : nil
        if previous?.endedAt != nil, !["SessionStart", "UserPromptSubmit"].contains(eventName) { return nil }
        if eventName == "PermissionDenied", previous?.status != .needsInput { return nil }
        if eventName == "SessionStart", input["source"] as? String == "compact" { return nil }
        if eventName == "PostToolBatch", previous?.detail == "Claude Code turn was interrupted" { return nil }
        let notification = (input["notification_type"] as? String) ?? notificationType
        if notification == "idle_prompt", previous?.status == .failed || previous?.status == .needsInput { return nil }
        guard var (status, detail) = statusAndDetail(
            eventName: eventName,
            notificationType: notification,
            input: input
        ) else {
            return nil
        }
        if eventName == "SessionEnd", previous?.status == .failed {
            status = .failed
            detail = previous?.detail ?? detail
        }

        var completedAt = previous?.completedAt
        var pendingStopAt: Date?
        if let stop = previous?.pendingStopAt,
           eventName == "UserPromptSubmit" || (eventName == "SessionEnd" && status != .failed)
            || now.timeIntervalSince(stop) >= Self.stopConfirmationDelay {
            completedAt = stop
        }
        if eventName == "Stop" { pendingStopAt = now }
        if eventName == "Notification", notification == "idle_prompt" { pendingStopAt = previous?.pendingStopAt }

        return ClaudeHookEventState(
            sessionId: sessionId,
            status: status,
            detail: detail,
            workspacePath: cwd,
            transcriptPath: input["transcript_path"] as? String ?? previous?.transcriptPath,
            updatedAt: now,
            completedAt: completedAt,
            endedAt: eventName == "SessionEnd" ? now : nil,
            pendingStopAt: pendingStopAt
        )
    }

    // shortcut: a later Stop hook can ask Claude to continue; wait briefly until a final-outcome event is available.
    public static let stopConfirmationDelay: TimeInterval = 3

    private static func statusAndDetail(
        eventName: String,
        notificationType: String?,
        input: [String: Any]
    ) -> (AgentStatus, String)? {
        switch eventName {
        case "SessionStart":
            return (.idle, "Claude Code session started")
        case "PreToolUse" where ["AskUserQuestion", "ExitPlanMode"].contains(input["tool_name"] as? String ?? ""):
            return (.needsInput, "Claude Code needs input")
        case "PostToolUseFailure" where input["is_interrupt"] as? Bool == true:
            return (.idle, "Claude Code turn was interrupted")
        case "UserPromptSubmit", "UserPromptExpansion", "PreToolUse", "PostToolUse",
             "PostToolUseFailure", "PostToolBatch", "ElicitationResult", "PermissionDenied",
             "TaskCreated", "SubagentStart":
            return (.working, "Claude Code is working")
        case "PermissionRequest":
            // Another hook can resolve this before Claude ever shows a prompt.
            return nil
        case "Elicitation":
            return (.needsInput, "Claude Code needs input")
        case "Notification":
            return notificationStatusAndDetail(notificationType: notificationType)
        case "Stop":
            return (.idle, "Last Claude Code turn completed")
        case "SessionEnd":
            return (.idle, "Claude Code session ended")
        case "SubagentStop", "TaskCompleted", "TeammateIdle":
            return nil
        case "StopFailure":
            return (.failed, "Claude Code stop failed")
        default:
            return nil
        }
    }

    /// Only genuine "blocked, needs you" notification types map to `needsInput`.
    /// `idle_prompt` ("your turn") and informational types (`auth_success`,
    /// `elicitation_complete`, `elicitation_response`) must NOT light the attention lamp —
    /// `idle_prompt` in particular can fire after every response.
    private static func notificationStatusAndDetail(notificationType: String?) -> (AgentStatus, String)? {
        switch notificationType {
        case "permission_prompt":
            return (.needsInput, "Claude Code needs permission")
        case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input", "quota_auto_resume_stale":
            return (.needsInput, "Claude Code needs input")
        case "quota_auto_resume_fired", "elicitation_complete":
            return (.working, "Claude Code is working")
        case "idle_prompt":
            return (.idle, "Claude Code is waiting for your next prompt")
        default:
            // Informational or unknown notification → no state change.
            return nil
        }
    }
}
