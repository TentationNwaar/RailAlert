import Foundation

/// Une observation du train surveillé, enregistrée peu avant son départ.
struct TripObservation: Codable, Hashable {
    let connectionID: String
    let plannedDeparture: Date
    let delayMinutes: Int?
    let cancelled: Bool
    let observedAt: Date
}

/// Ponctualité d'un jour de la semaine (ex. tous les mardis de la période).
struct WeekdayStats: Identifiable, Hashable {
    /// Convention `Calendar` : 1 = dimanche, 2 = lundi, ..., 7 = samedi.
    let weekday: Int
    let observed: Int
    let onTime: Int

    var id: Int { weekday }

    /// En dessous de ce nombre d'observations, un pourcentage serait trompeur : on ne l'affiche pas.
    static let minimumObservations = 3

    var hasEnoughData: Bool { observed >= Self.minimumObservations }
    var onTimeRate: Double? { hasEnoughData ? Double(onTime) / Double(observed) : nil }
}

/// Statistiques de ponctualité d'un trajet sur une période.
struct PunctualityStats {
    let days: Int
    let observed: Int
    let onTime: Int
    let delayed: Int
    let cancelled: Int
    /// Retard moyen des trains en retard (minutes).
    let averageDelay: Double?
    /// Résultat par jour de la semaine (seulement les jours observés).
    var byWeekday: [WeekdayStats] = []

    var onTimeRate: Double { observed == 0 ? 0 : Double(onTime) / Double(observed) }

    /// Retards et suppressions.
    var problems: Int { delayed + cancelled }

    /// Jour le plus risqué : seulement s'il y a au moins 2 jours avec assez de données
    /// et que ce jour est nettement moins ponctuel que la moyenne (15 points de moins).
    var riskiestDay: WeekdayStats? {
        let rated = byWeekday.filter(\.hasEnoughData)
        guard rated.count >= 2,
              let worst = rated.min(by: { ($0.onTimeRate ?? 1) < ($1.onTimeRate ?? 1) }),
              let rate = worst.onTimeRate, rate <= onTimeRate - 0.15
        else { return nil }
        return worst
    }
}

/// Historique de ponctualité, gardé 60 jours dans l'App Group.
///
/// Une observation est enregistrée à chaque vérification faite entre 45 min avant et 45 min après
/// le départ prévu ; pour un même train, on garde la plus récente (la plus proche de la réalité).
/// Les statistiques ne portent donc que sur les jours où l'app a pu vérifier le trajet.
final class TripHistoryStore {
    static let shared = TripHistoryStore()

    private let defaults = UserDefaults(suiteName: AppConfig.appGroupID) ?? .standard
    private let key = "history.v1"
    private let keepDays = 60

    private func loadAll() -> [UUID: [TripObservation]] {
        guard let data = defaults.data(forKey: key),
              let all = try? JSONDecoder().decode([UUID: [TripObservation]].self, from: data)
        else { return [:] }
        return all
    }

    private func saveAll(_ all: [UUID: [TripObservation]]) {
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }

    func observations(for tripID: UUID) -> [TripObservation] {
        loadAll()[tripID] ?? []
    }

    /// Enregistre l'état du train surveillé s'il part bientôt (ou vient de partir).
    func record(_ connection: ConnectionInfo, tripID: UUID, now: Date = .now) {
        guard abs(connection.plannedDeparture.timeIntervalSince(now)) <= 45 * 60 else { return }
        var all = loadAll()
        var list = all[tripID] ?? []
        list.removeAll { $0.connectionID == connection.id }
        list.append(TripObservation(connectionID: connection.id,
                                    plannedDeparture: connection.plannedDeparture,
                                    delayMinutes: connection.departureDelay,
                                    cancelled: connection.isCancelled,
                                    observedAt: now))
        let limit = now.addingTimeInterval(-Double(keepDays) * 24 * 3600)
        list = list.filter { $0.plannedDeparture >= limit }.sorted { $0.plannedDeparture < $1.plannedDeparture }
        all[tripID] = list
        saveAll(all)
    }

    func removeHistory(for tripID: UUID) {
        var all = loadAll()
        all[tripID] = nil
        saveAll(all)
    }

    /// Statistiques des `days` derniers jours, avec le seuil de retard du trajet.
    func stats(for trip: Trip, days: Int = 30, now: Date = .now) -> PunctualityStats {
        let since = now.addingTimeInterval(-Double(days) * 24 * 3600)
        let list = observations(for: trip.id).filter { $0.plannedDeparture >= since && $0.plannedDeparture <= now }
        let cancelled = list.filter(\.cancelled)
        let delayed = list.filter { !$0.cancelled && ($0.delayMinutes ?? 0) >= trip.delayThreshold }
        let onTime = list.count - cancelled.count - delayed.count
        let delays = delayed.compactMap(\.delayMinutes)
        let calendar = AppConfig.swissCalendar
        let byWeekday = Dictionary(grouping: list) { calendar.component(.weekday, from: $0.plannedDeparture) }
            .map { weekday, items in
                let late = items.filter { $0.cancelled || ($0.delayMinutes ?? 0) >= trip.delayThreshold }.count
                return WeekdayStats(weekday: weekday, observed: items.count, onTime: items.count - late)
            }
            .sorted { $0.weekday < $1.weekday }
        return PunctualityStats(
            days: days,
            observed: list.count,
            onTime: onTime,
            delayed: delayed.count,
            cancelled: cancelled.count,
            averageDelay: delays.isEmpty ? nil : Double(delays.reduce(0, +)) / Double(delays.count),
            byWeekday: byWeekday
        )
    }
}
