import Darwin
import Foundation
import AgentTrafficLightsCore

let inputData = FileHandle.standardInput.readDataToEndOfFile()
guard !inputData.isEmpty,
      let json = try? JSONSerialization.jsonObject(with: inputData) as? [String: Any] else {
    exit(0)
}

let root = ProcessInfo.processInfo.environment["AGENT_LIGHT_CLAUDE_HOOKS_DIR"]
    ?? "\(FileManager.default.homeDirectoryForCurrentUser.path)/.agent-traffic-lights/claude-hooks"
let rootURL = URL(fileURLWithPath: root, isDirectory: true)

// Retain the matcher argument for older Claude versions without notification_type.
let notificationType = CommandLine.arguments.dropFirst().first

guard let id = json["session_id"] as? String, !id.isEmpty else { exit(0) }
let fileURL = rootURL.appendingPathComponent("\(safeFileName(id)).json")
do {
    try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    let descriptor = open(rootURL.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
    guard descriptor >= 0 else { exit(0) }
    defer { close(descriptor) }
    guard flock(descriptor, LOCK_EX) == 0 else { exit(0) }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    let legacy = JSONDecoder()
    legacy.dateDecodingStrategy = .iso8601
    let previous = (try? Data(contentsOf: fileURL)).flatMap {
        (try? decoder.decode(ClaudeHookEventState.self, from: $0)) ?? (try? legacy.decode(ClaudeHookEventState.self, from: $0))
    }
    guard let state = ClaudeHookEventMapper.state(from: json, notificationType: notificationType, previous: previous) else {
        exit(0)
    }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(state)
    try data.write(to: fileURL, options: .atomic)
} catch {
    exit(0)
}

func safeFileName(_ value: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    let scalars = value.unicodeScalars.map { scalar in
        allowed.contains(scalar) ? Character(scalar) : "-"
    }
    let name = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return name.isEmpty ? "session" : name
}
