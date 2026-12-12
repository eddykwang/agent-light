import AgentTrafficLightsCore
import Foundation

struct MiniSignalModes: Codable, Equatable {
    var flashOnCompletion = true
    var projectPath: String?
    var nightEnabled = false
    var nightStartMinute = 22 * 60
    var nightEndMinute = 7 * 60
    var nightAttentionOnly = false

    func isNight(at date: Date, calendar: Calendar = .current) -> Bool {
        guard nightEnabled, (0..<1440).contains(nightStartMinute), (0..<1440).contains(nightEndMinute) else { return false }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        if nightStartMinute < nightEndMinute {
            return minute >= nightStartMinute && minute < nightEndMinute
        }
        return minute >= nightStartMinute || minute < nightEndMinute
    }

    func brightness(_ value: UInt8, at date: Date) -> UInt8 {
        isNight(at: date) ? Self.nightBrightness(value) : value
    }

    static func nightBrightness(_ value: UInt8) -> UInt8 {
        value == 0 ? 0 : UInt8(max(1, (Int(value) * 15 + 50) / 100))
    }

    func sessions(in snapshot: StatusSnapshot) -> [AgentSession] {
        guard let projectPath else { return snapshot.sessions }
        return snapshot.sessions.filter { MiniSignalProject.path(for: $0) == projectPath }
    }
}

struct MiniSignalProject: Equatable, Identifiable {
    let id: String
    let name: String

    static func path(for session: AgentSession) -> String? {
        guard let path = session.workspacePath, path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    static func choices(in sessions: [AgentSession]) -> [Self] {
        var projects: [String: Self] = [:]
        for session in sessions {
            guard let path = path(for: session), projects[path] == nil else { continue }
            let name = URL(fileURLWithPath: path).lastPathComponent
            projects[path] = Self(id: path, name: name.isEmpty ? path : name)
        }
        return projects.values.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }
}

struct MiniSignalStatus: Equatable {
    static let unavailable = Self(status: .unknown, session: nil, quieted: false)

    let status: AgentStatus
    let session: AgentSession?
    let quieted: Bool

    var needsAttention: Bool { status == .failed || status == .needsInput }
    var allowsCompletionFlash: Bool { status == .idle && !quieted }

    static func fresh(_ updatedAt: Date?, now: Date) -> Bool {
        guard let updatedAt else { return false }
        return (0...StatusStore.defaultFileStaleAfter).contains(now.timeIntervalSince(updatedAt))
    }

    static func resolve(_ snapshot: StatusSnapshot, sessions: [AgentSession], quiet: Bool, now: Date) -> Self {
        guard fresh(snapshot.updatedAt, now: now) else { return .unavailable }
        let status = StatusSnapshot(version: snapshot.version, updatedAt: snapshot.updatedAt, sessions: sessions,
                                    unavailableProviders: snapshot.unavailableProviders).aggregateStatus
        if quiet && status == .working {
            return Self(status: .idle, session: nil, quieted: true)
        }
        let active = status == .failed || status == .needsInput || status == .working
        let session = active ? sessions.filter { $0.status == status }.max {
            ($0.updatedAt ?? .distantPast) < ($1.updatedAt ?? .distantPast)
        } : nil
        return Self(status: status, session: session, quieted: false)
    }
}

struct MiniSignalCompletions {
    private struct SessionKey: Hashable {
        let provider: String
        let id: String
    }

    private let armedAfter: Date
    private var seen: [SessionKey: Date] = [:]

    init(after: Date) {
        armedAfter = after
    }

    mutating func observe(_ sessions: [AgentSession], now: Date) -> AgentSession? {
        let cutoff = max(armedAfter, now.addingTimeInterval(-5))
        seen = seen.filter { $0.value > cutoff }
        var latest: (session: AgentSession, date: Date)?
        for session in sessions {
            let key = SessionKey(provider: session.provider, id: session.id)
            guard let completedAt = session.completionMarker, completedAt <= now,
                  completedAt > max(cutoff, seen[key] ?? .distantPast) else { continue }
            seen[key] = completedAt
            if completedAt > (latest?.date ?? .distantPast) {
                latest = (session, completedAt)
            }
        }
        return latest?.session
    }
}
