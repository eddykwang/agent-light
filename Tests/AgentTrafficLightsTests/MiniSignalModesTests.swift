import AgentTrafficLightsCore
import XCTest
@testable import AgentTrafficLights

final class MiniSignalModesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 100)

    func testNightHoursCrossMidnightInTheSelectedCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: -8 * 3600)!
        let date = { (hour: Int) in
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: hour))!
        }
        var modes = MiniSignalModes(nightEnabled: true)
        XCTAssertFalse(modes.isNight(at: date(21), calendar: calendar))
        XCTAssertTrue(modes.isNight(at: date(22), calendar: calendar))
        XCTAssertTrue(modes.isNight(at: date(6), calendar: calendar))
        XCTAssertFalse(modes.isNight(at: date(7), calendar: calendar))
        modes.nightStartMinute = 10 * 60
        modes.nightEndMinute = 16 * 60
        XCTAssertTrue(modes.isNight(at: date(10), calendar: calendar))
        XCTAssertFalse(modes.isNight(at: date(16), calendar: calendar))
        modes.nightEndMinute = modes.nightStartMinute
        XCTAssertTrue(modes.isNight(at: date(12), calendar: calendar))
        XCTAssertEqual(modes.brightness(200, at: date(12)), 30)
        XCTAssertEqual(modes.brightness(1, at: date(12)), 1)
        XCTAssertEqual(modes.brightness(0, at: date(12)), 0)
        modes.nightEnabled = false
        XCTAssertEqual(modes.brightness(200, at: date(12)), 200)
    }

    func testProjectFocusKeepsAggregatePriorityAndIdentifiesTheActualSession() {
        let failure = session("other", status: .failed, path: "/other/SameName")
        let waiting = session("waiting", status: .needsInput, path: "/repo/SameName")
        let working = session("working", status: .working, path: "/repo/./SameName/")
        let snapshot = StatusSnapshot(version: 1, updatedAt: now, sessions: [failure, waiting, working])
        let projects = MiniSignalProject.choices(in: snapshot.sessions)
        XCTAssertEqual(projects.map(\.id), ["/other/SameName", "/repo/SameName"])
        XCTAssertEqual(projects.map(\.name), ["SameName", "SameName"])

        let modes = MiniSignalModes(projectPath: "/repo/SameName")
        let focused = modes.sessions(in: snapshot)
        XCTAssertEqual(snapshot.aggregateStatus, .failed)
        XCTAssertEqual(MiniSignalStatus.resolve(snapshot, sessions: focused, quiet: true, now: now).session, waiting)
        XCTAssertEqual(MiniSignalStatus.resolve(snapshot, sessions: [], quiet: false, now: now).status, .idle)
        XCTAssertEqual(MiniSignalStatus.resolve(snapshot, sessions: [working], quiet: false, now: now).session, working)
        let quiet = MiniSignalStatus.resolve(snapshot, sessions: [working], quiet: true, now: now)
        XCTAssertEqual(quiet.status, .idle)
        XCTAssertTrue(quiet.quieted)
        XCTAssertNil(quiet.session)
        XCTAssertEqual(MiniSignalStatus.resolve(snapshot, sessions: focused, quiet: false,
                                               now: now + StatusStore.defaultFileStaleAfter + 1), .unavailable)
    }

    func testCompletionFlashesOnlyOnNewExplicitTurnMarkers() {
        var completions = MiniSignalCompletions(after: now)
        XCTAssertNil(completions.observe([session("idle", status: .idle)], now: now + 1))
        XCTAssertNil(completions.observe([session("old", status: .idle, completedAt: now)], now: now + 1))
        let first = session("turn", status: .idle, completedAt: now + 2)
        XCTAssertEqual(completions.observe([first], now: now + 2), first)
        XCTAssertNil(completions.observe([], now: now + 3))
        XCTAssertNil(completions.observe([first], now: now + 4))
        XCTAssertNil(completions.observe([first], now: now + 10))
        let next = session("turn", status: .working, completedAt: now + 11)
        XCTAssertEqual(completions.observe([next], now: now + 11), next)
    }

    func testCompletionFlashLeavesAWorkingLightSteady() {
        let finished = session("finished", status: .idle, completedAt: now)
        let working = session("working", status: .working)
        let snapshot = StatusSnapshot(version: 1, updatedAt: now, sessions: [finished, working])
        XCTAssertFalse(MiniSignalStatus.resolve(snapshot, sessions: snapshot.sessions, quiet: false, now: now)
            .allowsCompletionFlash)
        XCTAssertTrue(MiniSignalStatus.resolve(snapshot, sessions: [finished], quiet: false, now: now)
            .allowsCompletionFlash)
    }

    private func session(_ id: String, status: AgentStatus, path: String = "/repo", completedAt: Date? = nil) -> AgentSession {
        AgentSession(id: id, provider: "codex", projectName: id, status: status, detail: nil,
                     workspacePath: path, threadURL: nil, updatedAt: now, completedAt: completedAt)
    }
}
