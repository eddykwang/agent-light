import AgentTrafficLightsCore
import AudioToolbox
import Foundation
import OSLog
@preconcurrency import UserNotifications

private let notificationLog = Logger(subsystem: "com.agenttrafficlights.AgentTrafficLights", category: "notifications")

enum SessionAlertSound {
    case completion
    case needsInput
    case system

    var resourceName: String? {
        switch self {
        case .completion:
            return "AgentLightCompletion.wav"
        case .needsInput:
            return "AgentLightNeedsInput.wav"
        case .system:
            return nil
        }
    }

    var notificationSound: UNNotificationSound? {
        // macOS can fall back to its default chime for a named bundle sound.
        resourceName == nil ? .default : nil
    }

    @MainActor
    func send(_ content: UNMutableNotificationContent, identifier: String) async throws {
        let center = UNUserNotificationCenter.current()
        content.sound = notificationSound
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))

        guard let resourceName,
              let url = Bundle.main.resourceURL?.appendingPathComponent(resourceName) else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized, settings.soundSetting == .enabled else { return }

        var soundID: SystemSoundID = 0
        let result = AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
        guard result == noErr else {
            notificationLog.error("Could not load \(resourceName, privacy: .public): \(result)")
            return
        }
        let playbackID = soundID
        AudioServicesPlayAlertSoundWithCompletion(playbackID) {
            AudioServicesDisposeSystemSoundID(playbackID)
        }
    }
}

@MainActor
final class SessionAlertNotifier {
    private var lastAttentionBySession: [String: AgentStatus] = [:]
    private var lastSessionsByID: [String: AgentSession] = [:]
    private var seenCompletions: [String: Date] = [:]
    private var firstObservation: Date?
    private let now: () -> Date
    private let foregroundPresenter = NotificationForegroundPresenter()
    private let post: (String, String, SessionAlertSound) -> Void

    init(now: @escaping () -> Date = Date.init, post: ((String, String, SessionAlertSound) -> Void)? = nil) {
        self.now = now
        self.post = post ?? { title, body, sound in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            Task { @MainActor in
                do {
                    try await sound.send(content, identifier: "agent-traffic-lights-\(UUID().uuidString)")
                } catch {
                    notificationLog.error("Could not send session notification: \(error.localizedDescription)")
                }
            }
        }

        if post == nil {
            UNUserNotificationCenter.current().delegate = foregroundPresenter
            prepareNotificationAuthorization()
        }
    }

    func update(
        aggregate status: AgentStatus,
        sessions: [AgentSession],
        hasUnavailableProviders: Bool = false,
        notifyOnAttention: Bool,
        notifyOnSessionCompletion: Bool,
        notifyOnAllCompletion: Bool
    ) {
        let observedAt = now()
        var finished: [AgentSession] = []
        for session in sessions {
            let key = session.identity
            if shouldPostCompletion(for: session, previous: lastSessionsByID[key], at: observedAt) {
                finished.append(session)
            }
            if let marker = session.completionMarker {
                seenCompletions[key] = max(seenCompletions[key] ?? .distantPast, marker)
            }
        }
        let currentSessions = sessionsByID(sessions)
        seenCompletions = seenCompletions.filter {
            observedAt.timeIntervalSince($0.value) < 3600 || currentSessions[$0.key] != nil
        }

        if notifyOnSessionCompletion {
            for session in finished {
                post(completionTitle(for: session), completionBody(for: session), .completion)
            }
        }

        if notifyOnAllCompletion, status == .idle, !hasUnavailableProviders,
           sessions.allSatisfy({ $0.status == .idle }), !finished.isEmpty {
            post("All agents are idle", allIdleBody(currentSessions: sessions), .completion)
        }

        updateAttentionStatus(sessions: sessions, notifyOnAttention: notifyOnAttention)
        lastSessionsByID = currentSessions
        if firstObservation == nil { firstObservation = observedAt }
    }

    private func shouldPostCompletion(for session: AgentSession, previous: AgentSession?, at observedAt: Date) -> Bool {
        guard session.status != .failed else { return false }

        if usesCompletionMarker(for: session) {
            // Edge-trigger on the provider's discrete completion marker: fire exactly once when a
            // strictly newer `completedAt` appears. This is immune to working/idle flapping and
            // fires the moment the turn ends instead of waiting for a later idle observation.
            guard let completedAt = session.completionMarker else { return false }
            if let seen = seenCompletions[session.identity], completedAt <= seen { return false }
            if previous != nil { return true }
            guard let firstObservation else { return false }
            // Same-second startup markers are ambiguous on the legacy wire format.
            return completedAt > max(firstObservation, observedAt.addingTimeInterval(-15))
                && completedAt <= observedAt
        }

        return previous?.status == .working && session.status == .idle
    }

    private func sessionsByID(_ sessions: [AgentSession]) -> [String: AgentSession] {
        var result: [String: AgentSession] = [:]
        for session in sessions {
            result[session.identity] = session
        }
        return result
    }

    private func updateAttentionStatus(sessions: [AgentSession], notifyOnAttention: Bool) {
        guard notifyOnAttention else {
            lastAttentionBySession.removeAll()
            return
        }

        var currentAttention: [String: AgentStatus] = [:]
        for session in sessions where session.status.requiresAttention {
            let status = session.status
            let key = session.identity
            guard currentAttention[key] == nil else { continue }
            currentAttention[key] = status
            if lastAttentionBySession[key] != status {
                post(
                    attentionTitle(for: session),
                    attentionBody(for: session),
                    status == .needsInput ? .needsInput : .system
                )
            }
        }
        lastAttentionBySession = currentAttention
    }

    private func completionTitle(for session: AgentSession) -> String {
        "\(providerName(for: session.provider)) finished: \(session.projectName)"
    }

    private func completionBody(for session: AgentSession) -> String {
        compactBody(parts: [
            session.status == .idle && session.detail?.localizedCaseInsensitiveContains("completed") == true
                ? session.detail : "A turn completed.",
            workspaceSummary(for: session)
        ])
    }

    private func allIdleBody(currentSessions sessions: [AgentSession]) -> String {
        let idleCount = sessions.filter { $0.status == .idle }.count

        if idleCount > 0 {
            return idleCount == 1
                ? "1 visible agent is idle."
                : "\(idleCount) visible agents are idle."
        }

        return "No visible agents are working."
    }

    private func attentionTitle(for session: AgentSession) -> String {
        let provider = providerName(for: session.provider)
        return session.status == .failed
            ? "\(provider) failed: \(session.projectName)"
            : "\(provider) needs input: \(session.projectName)"
    }

    private func attentionBody(for session: AgentSession) -> String {
        let fallback = session.status == .failed ? "The agent reported a failure." : "The agent is waiting for permission or input."
        return compactBody(parts: [
            cleanedDetail(session.detail, fallback: fallback),
            workspaceSummary(for: session)
        ])
    }

    private func providerName(for provider: String) -> String {
        switch provider {
        case "claude-code":
            return "Claude Code"
        case "codex":
            return "Codex"
        case "copilot-cli":
            return "Copilot CLI"
        default:
            return provider
        }
    }

    private func usesCompletionMarker(for session: AgentSession) -> Bool {
        session.usesCompletionMarker == true || ["codex", "claude-code", "copilot-cli"].contains(session.provider)
    }

    private func cleanedDetail(_ detail: String?, fallback: String) -> String {
        guard let detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return fallback
        }
        return detail
    }

    private func workspaceSummary(for session: AgentSession) -> String? {
        guard let path = session.workspacePath, !path.isEmpty else {
            return nil
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home {
            return "Workspace: ~"
        }
        if path.hasPrefix(home + "/") {
            return "Workspace: ~/" + String(path.dropFirst(home.count + 1))
        }
        return "Workspace: \(path)"
    }

    private func compactBody(parts: [String?]) -> String {
        parts
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func prepareNotificationAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else {
                return
            }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }
}

private final class NotificationForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

private extension AgentStatus {
    var requiresAttention: Bool {
        self == .needsInput || self == .failed
    }
}
