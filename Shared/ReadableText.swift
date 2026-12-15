import Foundation

/// Rend lisibles les longs textes officiels (travaux, perturbations, messages sur un train).
///
/// Le texte brut est un seul paragraphe. On le coupe en phrases, on retire les phrases
/// qui n'apportent rien (« vérifiez l'horaire en ligne », « plus d'informations sous... », excuses),
/// puis on range chaque phrase par thème : ce qui est supprimé, le remplacement, les horaires, le reste.
/// Fonctionne en français, allemand, italien et anglais (les textes arrivent dans la langue de l'app).
enum ReadableText {
    struct Point: Hashable, Identifiable {
        enum Kind: Int { case impact, replacement, schedule, info, cause }
        let kind: Kind
        let text: String
        var id: String { "\(kind.rawValue)|\(text)" }
    }

    /// Phrases utiles, rangées par thème (supprimé → remplacement → horaires → autres → cause).
    /// - Parameter knownCause: la cause est déjà affichée (ex. étiquette « Travaux ») :
    ///   on retire alors la phrase courte qui ne fait que la répéter.
    static func points(from raw: String, knownCause: Bool = false) -> [Point] {
        let points = sentences(in: raw).compactMap { sentence -> Point? in
            let lower = sentence.lowercased()
            if contains(lower, useless) { return nil }
            let text = clean(sentence)
            guard text.count > 2 else { return nil }
            let kind = kind(of: lower)
            if knownCause && kind == .cause { return nil }
            return Point(kind: kind, text: text)
        }
        // Ordre stable : par thème, puis dans l'ordre du texte d'origine.
        return points.enumerated()
            .sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }
            .map(\.element)
            .reduce(into: [Point]()) { result, point in
                if !result.contains(where: { $0.text == point.text }) { result.append(point) }
            }
    }

    /// Version courte pour une notification : les phrases utiles, sur des lignes séparées.
    static func compact(_ raw: String, knownCause: Bool = false, maxPoints: Int = 3) -> String {
        points(from: raw, knownCause: knownCause).prefix(maxPoints).map { "• " + $0.text }.joined(separator: "\n")
    }

    // MARK: Découpage

    /// Coupe aux fins de phrase (« . », « ! », « ? » suivis d'un espace) et aux retours à la ligne.
    /// Les dates comme 14.09.2026 ne sont pas coupées (pas d'espace après le point).
    private static func sentences(in raw: String) -> [String] {
        var result: [String] = []
        for line in raw.components(separatedBy: .newlines) {
            var current = ""
            let chars = Array(line)
            for (i, c) in chars.enumerated() {
                current.append(c)
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                if ".!?".contains(c), next == " ", !endsWithAbbreviation(current) {
                    result.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                }
            }
            let rest = current.trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { result.append(rest) }
        }
        return result.filter { !$0.isEmpty }
    }

    /// « env. », « p. ex. », « z. B. », « ca. » : ne pas couper la phrase.
    private static func endsWithAbbreviation(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["env.", "ex.", "z. b.", "ca.", "bzw.", "evtl.", "st.", "ste.", "max.", "min."].contains { lower.hasSuffix(" " + $0) || lower == $0 }
    }

    /// Retire les abréviations peu claires et les espaces en trop.
    private static func clean(_ sentence: String) -> String {
        var text = sentence
        for abbreviation in [" (EV)", " (EV-Bus)", " (BUS)"] {
            text = text.replacingOccurrences(of: abbreviation, with: "")
        }
        text = text.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
        if let first = text.first, first.isLowercase { text = first.uppercased() + text.dropFirst() }
        return text
    }

    // MARK: Classement

    private static func kind(of lower: String) -> Point.Kind {
        if contains(lower, replacement) { return .replacement }
        if contains(lower, impact) { return .impact }
        if contains(lower, schedule) { return .schedule }
        if lower.count < 70, contains(lower, cause) { return .cause }
        return .info
    }

    private static func contains(_ lower: String, _ words: [String]) -> Bool {
        words.contains { lower.contains($0) }
    }

    /// Phrases retirées : conseils génériques, renvois vers d'autres sites, excuses.
    private static let useless = [
        // FR
        "vérifier votre trajet", "horaire en ligne", "plus d'informations", "plus d’informations",
        "nous vous prions", "nous excusons", "veuillez nous excuser", "merci de votre compréhension",
        "renseignez-vous", "consultez l'horaire", "consultez l’horaire",
        // DE
        "online-fahrplan", "onlinefahrplan", "weitere informationen", "wir entschuldigen",
        "wir bitten um entschuldigung", "verständnis", "prüfen sie ihre verbindung", "informieren sie sich",
        // IT
        "orario online", "ulteriori informazioni", "maggiori informazioni", "ci scusiamo",
        "vi preghiamo di verificare", "verificate il vostro", "comprensione",
        // EN
        "online timetable", "more information", "further information", "we apologi",
        "check your connection", "check your journey", "thank you for your understanding",
    ]

    private static let replacement = [
        "bus de remplacement", "bus de substitution", "ersatzbus", "bahnersatz", "bus sostitutiv",
        "bus sostituti", "replacement bus", "rail replacement", "taxi",
    ]

    private static let impact = [
        "supprim", "interromp", "ne circule", "ne s'arrête", "ne s’arrête", "détourn", "retard",
        "fällt aus", "fallen aus", "unterbroch", "verkehrt nicht", "hält nicht", "umgeleitet", "verspät",
        "soppress", "interrott", "non circola", "non ferma", "deviat", "ritard",
        "cancel", "interrupt", "not run", "does not stop", "diverted", "delay",
    ]

    private static let schedule = [
        "dure du", "du lundi", "chaque nuit", "toutes les nuits", "jusqu'au", "jusqu’au",
        "dauert vom", "jeweils", "montag", "nachts", "bis am",
        "dura dal", "da lunedì", "ogni notte", "fino al",
        "lasts from", "from monday", "every night", "until",
    ]

    private static let cause = [
        "travaux", "en sont la cause", "en raison", "bauarbeiten", "grund dafür", "aufgrund",
        "lavori", "a causa", "la causa", "construction work", "caused by", "due to",
    ]
}
