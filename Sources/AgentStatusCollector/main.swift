import Foundation
import AgentTrafficLightsCore
import Darwin

let defaultPath = "\(FileManager.default.homeDirectoryForCurrentUser.path)/.agent-traffic-lights/status.json"
let statusPath = ProcessInfo.processInfo.environment["AGENT_TRAFFIC_LIGHTS_STATUS_PATH"] ?? defaultPath
let interval = ProcessInfo.processInfo.environment["AGENT_TRAFFIC_LIGHTS_INTERVAL"]
    .flatMap(TimeInterval.init) ?? 1.0
let parentPID = ProcessInfo.processInfo.environment["AGENT_TRAFFIC_LIGHTS_PARENT_PID"]
    .flatMap(Int32.init)
let claudeHooksEnabled = ProcessInfo.processInfo.environment["AGENT_TRAFFIC_LIGHTS_CLAUDE_HOOKS_ENABLED"] == "1"

let processChecker = LsofProcessChecker()
var claudeCounts: [String: Int]?
func claudeProcessCounts() -> [String: Int] {
    if let claudeCounts { return claudeCounts }
    let counts = processChecker.claudeCodeProcessCounts()
    claudeCounts = counts
    return counts
}

var openCodexPaths: (checkedAt: ContinuousClock.Instant, paths: Set<String>)?
func openCodexRollouts() -> Set<String> {
    let now = ContinuousClock.now
    // Only older rollouts need this check. Share the same five-second window across both consumers.
    if let openCodexPaths, openCodexPaths.checkedAt.duration(to: now) < .seconds(5) {
        return openCodexPaths.paths
    }
    let paths = processChecker.openCodexRolloutPaths()
    openCodexPaths = (now, paths)
    return paths
}

var sources: [any SessionSource] = [CodexHookSource()]
if claudeHooksEnabled {
    sources.append(ClaudeCodeHookSource(processCounts: claudeProcessCounts))
}
sources.append(CopilotHookSource())
sources.append(ClaudeCodeTranscriptSource())
sources.append(CodexRolloutSource(openRollouts: openCodexRollouts))

let runner = CollectorRunner(
    sources: sources,
    liveness: LsofLivenessFilter(checker: processChecker, openCodexRollouts: openCodexRollouts,
                                 claudeProcessCounts: claudeProcessCounts),
    writer: StatusFileWriter(),
    statusPath: statusPath
)
let codexControlSocket = AgentConfigurationPaths.codexHome()
    .appendingPathComponent("app-server-control/app-server-control.sock")
runner.codexRuntimeStatus = {
    guard !$0.isEmpty else { return [:] }
    return CodexRuntimeStatus.read(socketPath: codexControlSocket.resolvingSymlinksInPath().path, threadIDs: $0)
}

func parentIsAlive() -> Bool {
    guard let parentPID, parentPID > 1 else {
        return true
    }
    return kill(parentPID, 0) == 0
}

while parentIsAlive() {
    autoreleasepool {
        claudeCounts = nil
        do { try runner.runOnce() } catch {
            FileHandle.standardError.write(Data("collector error: \(error)\n".utf8))
        }
    }
    Thread.sleep(forTimeInterval: interval)
}
