import Foundation
import AgentTrafficLightsCore

struct StatusParser {
    struct ParseFailure: LocalizedError, Equatable {
        let message: String

        var errorDescription: String? {
            message
        }
    }

    func parse(data: Data) -> Result<StatusSnapshot, ParseFailure> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        do {
            let decoded = try decoder.decode(StatusSnapshot.self, from: data)
            return .success(deduplicated(decoded))
        } catch {
            return .failure(ParseFailure(message: error.localizedDescription))
        }
    }

    private func deduplicated(_ snapshot: StatusSnapshot) -> StatusSnapshot {
        var sessionsByKey: [String: AgentSession] = [:]
        var orderedKeys: [String] = []

        for session in snapshot.sessions {
            let key = session.identity

            guard let existing = sessionsByKey[key] else {
                sessionsByKey[key] = session
                orderedKeys.append(key)
                continue
            }

            let existingDate = existing.updatedAt ?? .distantPast
            let candidateDate = session.updatedAt ?? .distantPast

            // The completion marker is independent of status/recency, so keep the latest one
            // even when a newer record for the same session wins.
            let mergedCompletedAt = latest(existing.completionMarker, session.completionMarker)
            let winner = candidateDate >= existingDate ? session : existing
            sessionsByKey[key] = winner.withCompletedAt(mergedCompletedAt)
        }

        return StatusSnapshot(
            version: snapshot.version,
            updatedAt: snapshot.updatedAt,
            sessions: orderedKeys.compactMap { sessionsByKey[$0] },
            unavailableProviders: snapshot.unavailableProviders
        )
    }

    private func latest(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (l?, r?): return max(l, r)
        default: return lhs ?? rhs
        }
    }

}
