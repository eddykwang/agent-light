import AgentTrafficLightsCore
import XCTest
@testable import AgentTrafficLights

@MainActor
final class SessionAlertNotifierTests: XCTestCase {
    func testCustomSoundsDoNotRequestSystemNotificationPlayback() {
        XCTAssertEqual(SessionAlertSound.completion.resourceName, "AgentLightCompletion.wav")
        XCTAssertEqual(SessionAlertSound.needsInput.resourceName, "AgentLightNeedsInput.wav")
        XCTAssertNil(SessionAlertSound.completion.notificationSound)
        XCTAssertNil(SessionAlertSound.needsInput.notificationSound)
        XCTAssertNil(SessionAlertSound.system.resourceName)
        XCTAssertNotNil(SessionAlertSound.system.notificationSound)
    }

    func testFiresOnlyOnTransitionIntoAttention() {
        var sounds: [SessionAlertSound] = []
        let notifier = SessionAlertNotifier(post: { _, _, sound in sounds.append(sound) })

        for status in [AgentStatus.working, .needsInput, .needsInput, .failed, .idle, .needsInput] {
            notifier.update(aggregate: status, sessions: [session(id: "a", status: status)],
                            notifyOnAttention: true, notifyOnSessionCompletion: false, notifyOnAllCompletion: false)
        }

        XCTAssertEqual(sounds, [.needsInput, .system, .needsInput])
    }

    func testAllIdleRequiresExplicitCodexCompletion() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(aggregate: .idle, sessions: [], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        let completed = session(id: "a", status: .idle, completedAt: Date(timeIntervalSince1970: 100))
        notifier.update(aggregate: .idle, sessions: [completed], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .idle, sessions: [completed], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .failed, sessions: [session(id: "a", status: .failed)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .idle, sessions: [session(id: "a", status: .idle)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        notifier.update(aggregate: .idle, sessions: [session(id: "a", status: .idle)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)

        XCTAssertEqual(posted, ["All agents are idle"])
    }

    func testQuickFirstSeenCompletionNotifiesOnceButStartupHistoryDoesNot() {
        var now = Date(timeIntervalSince1970: 100)
        var posted: [String] = []
        let notifier = SessionAlertNotifier(now: { now }, post: { title, _, _ in posted.append(title) })
        func push(_ sessions: [AgentSession]) {
            notifier.update(aggregate: .idle, sessions: sessions, notifyOnAttention: false,
                            notifyOnSessionCompletion: true, notifyOnAllCompletion: false)
        }
        push([session(id: "historical", status: .idle, completedAt: now.addingTimeInterval(-1))])
        now.addTimeInterval(0.9)
        let a = session(id: "fast", status: .idle, completedAt: now)
        push([a]); push([]); push([a])
        now.addTimeInterval(0.05)
        push([session(id: "fast", status: .idle, completedAt: now)])
        XCTAssertEqual(posted.count, 2)
    }

    func testUnknownAndUnavailableSuppressAllIdle() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })
        func push(_ status: AgentStatus, extra: [AgentSession] = [], unavailable: Bool = false, marker: Double? = nil) {
            let sessions = [session(id: "a", status: status, completedAt: marker.map(Date.init(timeIntervalSince1970:)))] + extra
            notifier.update(aggregate: status, sessions: sessions, hasUnavailableProviders: unavailable,
                            notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: true)
        }
        push(.working)
        push(.idle, extra: [session(id: "b", status: .unknown)], marker: 100)
        push(.working)
        push(.idle, unavailable: true, marker: 101)
        XCTAssertTrue(posted.isEmpty)
    }

    func testDoesNotFireAggregateCompletionWhenAllCompletionNotificationsAreDisabled() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: false)
        notifier.update(aggregate: .idle, sessions: [session(id: "a", status: .idle, completedAt: Date())], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: false)

        XCTAssertTrue(posted.isEmpty)
    }

    func testFiresWhenIndividualSessionMovesFromWorkingToIdle() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(
            aggregate: .working,
            sessions: [
                session(id: "garden", projectName: "Demo API", status: .working),
                session(id: "trains", projectName: "Demo Website", status: .working)
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .working,
            sessions: [
                session(id: "garden", projectName: "Demo API", status: .idle, completedAt: Date(timeIntervalSince1970: 100)),
                session(id: "trains", projectName: "Demo Website", status: .working)
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .working,
            sessions: [
                session(id: "garden", projectName: "Demo API", status: .idle, completedAt: Date(timeIntervalSince1970: 100)),
                session(id: "trains", projectName: "Demo Website", status: .working)
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted, ["Codex finished: Demo API"])
    }

    func testCodexDisappearanceDoesNotImplyCompletion() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(
            aggregate: .working,
            sessions: [session(id: "garden", projectName: "Demo API", status: .working)],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .idle,
            sessions: [],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )

        XCTAssertTrue(posted.isEmpty)
    }

    func testCodexDisappearanceDoesNotNotifyWhileAnotherKeepsWorking() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(
            aggregate: .working,
            sessions: [
                session(id: "garden", projectName: "Demo API", status: .working),
                session(id: "trains", projectName: "Demo Website", status: .working)
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .working,
            sessions: [session(id: "trains", projectName: "Demo Website", status: .working)],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )

        XCTAssertTrue(posted.isEmpty)
    }

    func testDoesNotFireIndividualCompletionWhenDisabled() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(aggregate: .working, sessions: [session(id: "a", status: .working)], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: false)
        notifier.update(aggregate: .idle, sessions: [session(id: "a", status: .idle, completedAt: Date())], notifyOnAttention: false, notifyOnSessionCompletion: false, notifyOnAllCompletion: false)

        XCTAssertTrue(posted.isEmpty)
    }

    func testDuplicateSessionIDsDoNotCrashNotifier() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(
            aggregate: .working,
            sessions: [
                session(id: "duplicate", projectName: "Older", status: .working),
                session(id: "duplicate", projectName: "Newer", status: .working)
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .idle,
            sessions: [
                session(id: "duplicate", projectName: "Newer", status: .idle, completedAt: Date())
            ],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted, ["Codex finished: Newer"])
    }

    func testClaudeCodeCompletionFiresImmediatelyOnStopMarker() {
        var posted: [(String, String)] = []
        let notifier = SessionAlertNotifier(post: { title, body, _ in posted.append((title, body)) })
        let workspacePath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/garden-copilot")
            .path
        let stopAt = Date(timeIntervalSince1970: 1000)

        func claude(status: AgentStatus, detail: String, completedAt: Date?) -> AgentSession {
            session(id: "garden", provider: "claude-code", projectName: "Garden Copilot",
                    status: status, detail: detail, workspacePath: workspacePath, completedAt: completedAt)
        }

        notifier.update(
            aggregate: .working,
            sessions: [claude(status: .working, detail: "Claude Code is working", completedAt: nil)],
            notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: false
        )
        // The Stop hook stamps completedAt — the notification fires right away, without waiting
        // for Claude's delayed idle_prompt.
        notifier.update(
            aggregate: .idle,
            sessions: [claude(status: .idle, detail: "Last Claude Code turn completed", completedAt: stopAt)],
            notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted.map(\.0), ["Claude Code finished: Garden Copilot"])
        XCTAssertEqual(posted.map(\.1), ["Last Claude Code turn completed Workspace: ~/Documents/garden-copilot"])
    }

    func testClaudeCodeCompletionFiresOncePerTurnDespiteStatusFlapping() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })
        let workspacePath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/garden-copilot")
            .path
        let firstStop = Date(timeIntervalSince1970: 1000)
        let secondStop = Date(timeIntervalSince1970: 2000)

        func claude(status: AgentStatus, completedAt: Date?) -> AgentSession {
            session(id: "garden", provider: "claude-code", projectName: "Garden Copilot",
                    status: status, detail: "d", workspacePath: workspacePath, completedAt: completedAt)
        }

        func push(_ status: AgentStatus, _ completedAt: Date?) {
            notifier.update(
                aggregate: status, sessions: [claude(status: status, completedAt: completedAt)],
                notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: false
            )
        }

        push(.working, nil)
        push(.idle, firstStop)      // turn 1 completes → fires
        // Status wobbles (long-tool false idle, transcript race) but the completion marker is
        // unchanged, so no spurious repeats.
        push(.working, firstStop)
        push(.idle, firstStop)
        push(.working, firstStop)
        // A genuinely new turn finishes → a strictly newer marker → fires again.
        push(.working, nil)
        push(.idle, secondStop)

        XCTAssertEqual(posted, ["Claude Code finished: Garden Copilot", "Claude Code finished: Garden Copilot"])
    }

    func testAttentionNotificationNamesAgentProjectAndReason() {
        var posted: [(String, String)] = []
        let notifier = SessionAlertNotifier(post: { title, body, _ in posted.append((title, body)) })
        let workspacePath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/garden-copilot")
            .path

        notifier.update(
            aggregate: .needsInput,
            sessions: [
                session(
                    id: "garden",
                    provider: "claude-code",
                    projectName: "Garden Copilot",
                    status: .needsInput,
                    detail: "Claude Code needs permission",
                    workspacePath: workspacePath
                )
            ],
            notifyOnAttention: true,
            notifyOnSessionCompletion: false,
            notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted.map(\.0), ["Claude Code needs input: Garden Copilot"])
        XCTAssertEqual(posted.map(\.1), ["Claude Code needs permission Workspace: ~/Documents/garden-copilot"])
    }

    func testCopilotCompletionUsesMarkerAndProviderName() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })
        let completedAt = Date(timeIntervalSince1970: 1_000)

        notifier.update(
            aggregate: .working,
            sessions: [session(id: "cp", provider: "copilot-cli", projectName: "Demo", status: .working)],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .idle,
            sessions: [session(
                id: "cp",
                provider: "copilot-cli",
                projectName: "Demo",
                status: .idle,
                completedAt: completedAt
            )],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )
        notifier.update(
            aggregate: .idle,
            sessions: [session(
                id: "cp",
                provider: "copilot-cli",
                projectName: "Demo",
                status: .idle,
                completedAt: completedAt
            )],
            notifyOnAttention: false,
            notifyOnSessionCompletion: true,
            notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted, ["Copilot CLI finished: Demo"])
    }

    func testCopilotAttentionUsesProviderName() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })

        notifier.update(
            aggregate: .needsInput,
            sessions: [session(id: "cp", provider: "copilot-cli", projectName: "Demo", status: .needsInput)],
            notifyOnAttention: true,
            notifyOnSessionCompletion: false,
            notifyOnAllCompletion: false
        )

        XCTAssertEqual(posted, ["Copilot CLI needs input: Demo"])
    }

    func testNewYellowAlertsNotifyWhileAnotherAgentKeepsTheLightRed() {
        var posted: [String] = []
        var sounds: [SessionAlertSound] = []
        let notifier = SessionAlertNotifier(post: { title, _, sound in
            posted.append(title)
            sounds.append(sound)
        })
        let red = session(id: "red", provider: "claude-code", projectName: "Red", status: .failed)
        let yellow = session(id: "yellow", projectName: "Yellow", status: .needsInput)
        let second = session(id: "yellow", provider: "copilot-cli", projectName: "Another", status: .needsInput)
        func push(_ sessions: [AgentSession]) {
            notifier.update(aggregate: .failed, sessions: sessions, notifyOnAttention: true,
                            notifyOnSessionCompletion: false, notifyOnAllCompletion: false)
        }

        push([red])
        push([red, yellow, second])
        push([second, yellow, red])
        push([red, session(id: "yellow", status: .working), second])
        push([red, yellow, second])

        XCTAssertEqual(posted, ["Claude Code failed: Red", "Codex needs input: Yellow",
                                "Copilot CLI needs input: Another", "Codex needs input: Yellow"])
        XCTAssertEqual(sounds, [.system, .needsInput, .needsInput, .needsInput])
    }

    func testCodexHookCompletionUsesMarkerOnceEvenAfterNeedsInput() {
        var posted: [String] = []
        var sounds: [SessionAlertSound] = []
        let notifier = SessionAlertNotifier(post: { title, _, sound in
            posted.append(title)
            sounds.append(sound)
        })
        let marker = Date(timeIntervalSince1970: 100)
        notifier.update(aggregate: .needsInput, sessions: [session(id: "codex-hook", status: .needsInput)], notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: true)
        let done = session(id: "codex-hook", status: .idle, completedAt: marker)
        notifier.update(aggregate: .idle, sessions: [done], notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: true)
        notifier.update(aggregate: .working, sessions: [session(id: "codex-hook", status: .working, completedAt: marker)], notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: false)
        notifier.update(aggregate: .idle, sessions: [done], notifyOnAttention: false, notifyOnSessionCompletion: true, notifyOnAllCompletion: false)
        XCTAssertEqual(posted, ["Codex finished: Project", "All agents are idle"])
        XCTAssertEqual(sounds, [.completion, .completion])
    }

    func testCodexHookInterruptionAndDisappearanceDoNotNotifyCompletion() {
        var posted: [String] = []
        let notifier = SessionAlertNotifier(post: { title, _, _ in posted.append(title) })
        func push(_ status: AgentStatus, present: Bool = true, completedAt: Date? = nil) {
            let hookSession = session(id: "hook", status: status, completedAt: completedAt, usesCompletionMarker: true)
            notifier.update(aggregate: status, sessions: present ? [hookSession] : [], notifyOnAttention: false,
                            notifyOnSessionCompletion: true, notifyOnAllCompletion: true)
        }
        push(.working)
        push(.idle)
        push(.working)
        push(.idle, present: false)
        XCTAssertTrue(posted.isEmpty)
        push(.working)
        push(.idle, completedAt: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(posted.count, 2)
    }

    private func session(
        id: String,
        provider: String = "codex",
        projectName: String = "Project",
        status: AgentStatus,
        detail: String? = nil,
        workspacePath: String? = nil,
        completedAt: Date? = nil,
        usesCompletionMarker: Bool? = nil
    ) -> AgentSession {
        AgentSession(
            id: id,
            provider: provider,
            projectName: projectName,
            status: status,
            detail: detail,
            workspacePath: workspacePath,
            threadURL: nil,
            updatedAt: nil,
            completedAt: completedAt,
            usesCompletionMarker: usesCompletionMarker
        )
    }
}
