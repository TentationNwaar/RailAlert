import SwiftUI

/// Formulaire de création / modification d'un trajet.
struct TripEditorView: View {
    @Environment(\.dismiss) private var dismiss

    private let original: Trip?
    private let onSave: (Trip) -> Void
    /// Titre imposé (ex. « Trajet retour ») ; sinon « Nouveau trajet » ou « Modifier le trajet ».
    private let customTitle: String?

    @State private var from: Station?
    @State private var to: Station?
    @State private var via: Station?
    @State private var hasUsualTime: Bool
    @State private var time: Date
    @State private var weekdays: Set<Int>
    @State private var notify: Bool
    @State private var threshold: Int

    /// `trip` : trajet à modifier, ou modèle prérempli (ex. trajet retour) quand `title` est donné.
    init(trip: Trip? = nil, title: String? = nil, onSave: @escaping (Trip) -> Void) {
        self.original = trip
        self.onSave = onSave
        self.customTitle = title
        _from = State(initialValue: trip?.from)
        _to = State(initialValue: trip?.to)
        _via = State(initialValue: trip?.via)
        _hasUsualTime = State(initialValue: trip?.hasUsualTime ?? true)
        let hour = trip?.usualHour ?? 7
        let minute = trip?.usualMinute ?? 30
        let initialTime = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
        _time = State(initialValue: initialTime)
        _weekdays = State(initialValue: trip?.weekdays ?? [2, 3, 4, 5, 6])
        _notify = State(initialValue: trip?.notificationsEnabled ?? true)
        _threshold = State(initialValue: trip?.delayThreshold ?? 3)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        StationSearchView(title: t("Gare de départ")) { from = $0 }
                    } label: {
                        StationRow(label: t("Départ"), station: from, icon: "circle")
                    }
                    NavigationLink {
                        StationSearchView(title: t("Gare d'arrivée")) { to = $0 }
                    } label: {
                        StationRow(label: t("Arrivée"), station: to, icon: "mappin.circle.fill")
                    }
                    NavigationLink {
                        StationSearchView(title: t("Passer par")) { via = $0 }
                    } label: {
                        StationRow(label: t("Passer par"), station: via, icon: "arrow.triangle.turn.up.right.circle",
                                   placeholder: t("Facultatif"))
                    }
                    if via != nil {
                        Button(role: .destructive) { via = nil } label: {
                            Label(t("Retirer la gare intermédiaire"), systemImage: "xmark.circle")
                        }
                    }
                    if from != nil || to != nil {
                        Button {
                            let previousFrom = from
                            from = to
                            to = previousFrom
                        } label: {
                            Label(t("Inverser le sens"), systemImage: "arrow.up.arrow.down")
                        }
                    }
                } header: {
                    Text(t("Trajet"))
                } footer: {
                    Text(t("« Passer par » sert quand ton trajet habituel n'est pas le plus rapide : Rail Alert cherche alors le trajet qui passe par cette gare (par exemple Prilly-Malley)."))
                }

                Section {
                    Toggle(t("Heure habituelle"), isOn: $hasUsualTime.animation())
                    if hasUsualTime {
                        DatePicker(t("Départ vers"), selection: $time, displayedComponents: .hourAndMinute)
                            .environment(\.locale, AppLanguage.current.locale)
                        WeekdayPicker(selection: $weekdays)
                            .padding(.vertical, 4)
                    }
                } footer: {
                    Text(hasUsualTime
                         ? t("Rail Alert surveille le train le plus proche de cette heure, les jours choisis.")
                         : t("Rail Alert surveille simplement le prochain départ."))
                }

                Section {
                    Toggle(t("Notifications"), isOn: $notify)
                    Stepper(t("Alerte dès %ld min de retard", threshold), value: $threshold, in: 1...30)
                } header: {
                    Text(t("Alertes"))
                } footer: {
                    Text(t("Une suppression déclenche toujours une alerte."))
                }
            }
            .navigationTitle(customTitle ?? (original == nil ? t("Nouveau trajet") : t("Modifier le trajet")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("Annuler")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Enregistrer")) { save() }
                        .disabled(from == nil || to == nil || from == to)
                }
            }
        }
    }

    private func save() {
        guard let from, let to else { return }
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        var trip = original ?? Trip(from: from, to: to)
        trip.from = from
        trip.to = to
        trip.via = (via == from || via == to) ? nil : via
        trip.usualHour = hasUsualTime ? components.hour : nil
        trip.usualMinute = hasUsualTime ? components.minute : nil
        trip.weekdays = weekdays
        trip.notificationsEnabled = notify
        trip.delayThreshold = threshold
        onSave(trip)
        dismiss()
    }
}

// MARK: - Ligne "Départ : Montreux"

private struct StationRow: View {
    let label: String
    let station: Station?
    let icon: String
    var placeholder: String = t("Choisir")

    var body: some View {
        HStack {
            Image(systemName: icon).foregroundStyle(Theme.accent)
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(station?.name ?? placeholder)
                .foregroundStyle(station == nil ? Color.secondary : Color.primary)
        }
    }
}

// MARK: - Choix des jours

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    /// Ordre lundi → dimanche, avec les numéros de `Calendar` (1 = dimanche).
    private struct Day: Identifiable {
        let id: Int
        let letter: String
    }

    /// Nom complet du jour pour VoiceOver ("lundi", "Montag"...).
    private func fullName(_ weekday: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.current.locale
        return calendar.standaloneWeekdaySymbols[weekday - 1]
    }

    /// Lundi → dimanche, avec l'initiale du jour dans la langue choisie ("L", "Mo", "L", "M"...).
    private var days: [Day] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.current.locale
        let letters = calendar.veryShortStandaloneWeekdaySymbols // index 0 = dimanche
        return [2, 3, 4, 5, 6, 7, 1].map { Day(id: $0, letter: letters[$0 - 1]) }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(days) { day in
                let isOn = selection.contains(day.id)
                Button {
                    if isOn { selection.remove(day.id) } else { selection.insert(day.id) }
                } label: {
                    Text(day.letter)
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isOn ? Theme.accent : Color.white.opacity(0.08), in: Circle())
                        .foregroundStyle(isOn ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fullName(day.id))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

// MARK: - Recherche de gare

struct StationSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var onSelect: (Station) -> Void

    @State private var query = ""
    @State private var results: [Station] = []
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var locationDenied = false
    @State private var recents = RecentStations.load()
    @State private var nearby: [NearbyStation] = []
    @State private var isLocating = false
    @State private var locator = LocationProvider()

    private var queryIsEmpty: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            if let errorText {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorText).foregroundStyle(Theme.redText).font(.footnote)
                    if locationDenied {
                        Button(t("Ouvrir les réglages de l'iPhone")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
            if queryIsEmpty {
                // Position actuelle : propose les gares et arrêts autour de soi.
                Section {
                    Button { Task { await locate() } } label: {
                        HStack {
                            Image(systemName: "location.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                            Text(t("Utiliser ma position actuelle"))
                            Spacer()
                            if isLocating { ProgressView() }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLocating)
                }
                if !nearby.isEmpty {
                    Section(t("Gares à proximité")) {
                        ForEach(nearby) { item in
                            row(item.station, icon: "location.circle", detail: item.distance.map(Self.distanceText))
                        }
                    }
                }
                // Champ vide : on propose les dernières gares choisies (moins de frappe).
                if !recents.isEmpty {
                    Section {
                        ForEach(recents) { station in
                            row(station, icon: "clock.arrow.circlepath")
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { removeRecent(station) } label: {
                                        Label(t("Supprimer"), systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        HStack {
                            Text(t("Gares récentes"))
                            Spacer()
                            Button(t("Tout effacer")) { clearRecents() }
                                .font(.footnote)
                                .textCase(nil)
                        }
                    }
                }
            }
            ForEach(results) { station in row(station, icon: "tram.fill") }
        }
        .overlay {
            if isSearching && results.isEmpty { ProgressView() }
        }
        .navigationTitle(title)
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: t("Nom de la gare"))
        .autocorrectionDisabled()
        // Recherche déclenchée 0,3 s après la dernière frappe.
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            guard query.trimmingCharacters(in: .whitespaces).count >= 2 else {
                results = []
                return
            }
            isSearching = true
            defer { isSearching = false }
            do {
                results = try await StationService.shared.search(query)
                errorText = nil
            } catch {
                if !Task.isCancelled { errorText = t("Recherche impossible : %@", error.localizedDescription) }
            }
        }
    }
}

private extension StationSearchView {
    static func distanceText(_ meters: Int) -> String {
        meters < 1000 ? "\(meters) m" : String(format: "%.1f km", Double(meters) / 1000)
    }

    func removeRecent(_ station: Station) {
        RecentStations.remove(station)
        recents = RecentStations.load()
    }

    func clearRecents() {
        RecentStations.clear()
        recents = []
    }

    /// Cherche les gares autour de la position actuelle.
    func locate() async {
        isLocating = true
        locationDenied = false
        errorText = nil
        defer { isLocating = false }
        do {
            let location = try await locator.currentLocation()
            let found = try await StationService.shared.nearby(latitude: location.coordinate.latitude,
                                                               longitude: location.coordinate.longitude)
            nearby = Array(found.prefix(10))
            if nearby.isEmpty { errorText = t("Aucune gare trouvée à proximité.") }
        } catch LocationError.denied {
            locationDenied = true
            errorText = t("Position refusée. Autorise-la dans les réglages de l'iPhone pour trouver les gares proches.")
        } catch LocationError.unavailable {
            errorText = t("Position introuvable pour le moment. Réessaie dans un instant.")
        } catch {
            errorText = t("Recherche impossible : %@", error.localizedDescription)
        }
    }

    func row(_ station: Station, icon: String, detail: String? = nil) -> some View {
        Button {
            RecentStations.add(station)
            onSelect(station)
            dismiss()
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(station.name)
                Spacer()
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Les 6 dernières gares choisies, proposées quand le champ de recherche est vide.
enum RecentStations {
    private static let key = "recentStations"

    static func load() -> [Station] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stations = try? JSONDecoder().decode([Station].self, from: data)
        else { return [] }
        return stations
    }

    static func remove(_ station: Station) {
        save(load().filter { $0.id != station.id })
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    private static func save(_ stations: [Station]) {
        if let data = try? JSONEncoder().encode(stations) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func add(_ station: Station) {
        var stations = load().filter { $0.id != station.id }
        stations.insert(station, at: 0)
        save(Array(stations.prefix(6)))
    }
}
