import Foundation

/// Vérifie l'état d'un trajet : retrouve le train habituel et ses alternatives.
enum TripChecker {
    static func report(for trip: Trip, now: Date = .now) async throws -> TripReport {
        // 1. Quel départ surveiller ?
        //    On garde l'heure habituelle "valable" jusqu'à 30 min après,
        //    pour suivre un train en retard qui n'est pas encore parti.
        let anchor = trip.nextOccurrence(after: now.addingTimeInterval(-30 * 60))

        // 2. On interroge l'horaire 45 min avant ce départ,
        //    pour avoir aussi les départs précédents (au moins 2 sur la plupart des lignes).
        let queryStart = anchor.map { max($0.addingTimeInterval(-45 * 60), now.addingTimeInterval(-60)) } ?? now
        let all = try await TimetableService.shared.connections(
            from: trip.from, to: trip.to, via: trip.via, at: queryStart, count: 10
        )

        // 3. On retire les trains déjà partis.
        let stillRelevant = all.filter { $0.expectedDeparture >= now.addingTimeInterval(-60) }

        // 4. Train surveillé : le plus proche de l'heure habituelle (±15 min), sinon le prochain.
        var focus = anchor.flatMap { pickFocus(in: stillRelevant, near: $0) }
        if focus == nil { focus = stillRelevant.first }

        let upcoming = stillRelevant.filter { $0.plannedDeparture >= (focus?.plannedDeparture ?? now) }

        // Les 2 départs juste avant le train surveillé (déjà partis exclus).
        let previous = Array(stillRelevant.filter { $0.plannedDeparture < (focus?.plannedDeparture ?? now) }.suffix(2))

        let report = TripReport(trip: trip, focus: focus, upcoming: upcoming, fetchedAt: now, previous: previous)
        TripStore.shared.saveReport(report)
        // Historique de ponctualité (seulement si le train part bientôt ou vient de partir).
        if let focus { TripHistoryStore.shared.record(focus, tripID: trip.id, now: now) }
        return report
    }

    /// Départ le plus proche de l'heure habituelle (±15 min).
    /// À heure égale, on préfère l'itinéraire qui part de la gare choisie (sans marche vers un autre arrêt),
    /// puis celui qui arrive le plus tôt : l'horaire propose souvent plusieurs itinéraires pour le même départ.
    static func pickFocus(in connections: [ConnectionInfo], near anchor: Date) -> ConnectionInfo? {
        func score(_ c: ConnectionInfo) -> TimeInterval {
            abs(c.plannedDeparture.timeIntervalSince(anchor)) + (c.startsWithWalk == true ? 6 * 60 : 0)
        }
        return connections
            .filter { abs($0.plannedDeparture.timeIntervalSince(anchor)) <= 15 * 60 }
            .min { (score($0), $0.plannedArrival) < (score($1), $1.plannedArrival) }
    }

    /// Choisit le trajet à mettre en avant (widget) : celui dont l'heure habituelle arrive en premier.
    static func mostRelevantTrip(in trips: [Trip], now: Date = .now) -> Trip? {
        let timed = trips.compactMap { trip -> (Trip, Date)? in
            guard let next = trip.nextOccurrence(after: now.addingTimeInterval(-30 * 60)) else { return nil }
            return (trip, next)
        }
        if let soonest = timed.min(by: { $0.1 < $1.1 }) { return soonest.0 }
        return trips.first
    }
}
