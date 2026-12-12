import AgentTrafficLightsCore
import XCTest
@testable import AgentTrafficLights

@MainActor
final class StatusFileWatcherTests: XCTestCase {
    func testReloadsAtomicReplacementsWithoutWaitingForFallback() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path
        let watcher = StatusFileWatcher()
        defer { watcher.stop() }
        let store = StatusStore()
        let working = expectation(description: "working update")
        let needsInput = expectation(description: "yellow update")
        var target: XCTestExpectation?
        watcher.start(path: path, fallbackInterval: 60) { path, fallback in
            if store.reload(from: path), !fallback {
                target?.fulfill()
                target = nil
            }
        }

        let writer = StatusFileWriter()
        for (status, expectation) in [(AgentStatus.working, working), (.needsInput, needsInput)] {
            target = expectation
            let session = AgentSession(id: "test", provider: "codex", projectName: "Fixture", status: status,
                detail: nil, workspacePath: nil, threadURL: nil, updatedAt: nil)
            try writer.write(StatusSnapshot(version: 1, updatedAt: Date(), sessions: [session]), to: path)
            await fulfillment(of: [expectation], timeout: 1)
            XCTAssertEqual(store.aggregateStatus, status)
        }
    }

    func testFallbackFindsDirectoryCreatedAfterStartup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("status.json").path
        let watcher = StatusFileWatcher()
        defer { watcher.stop() }
        let store = StatusStore()
        let loaded = expectation(description: "fresh snapshot loaded after directory appears")
        watcher.start(path: path, fallbackInterval: 0.1) { path, fallback in
            if store.reload(from: path), fallback { loaded.fulfill() }
        }
        try StatusFileWriter().write(StatusSnapshot(version: 1, updatedAt: Date(), sessions: []), to: path)
        await fulfillment(of: [loaded], timeout: 1)
        XCTAssertEqual(store.aggregateStatus, .idle)
    }
}
