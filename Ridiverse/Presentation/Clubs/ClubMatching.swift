import Foundation

/// Thema, zu dem ein Club passen kann (aus der eigenen Garage oder den Fahrzeugarten im Profil).
struct ClubTopic: Equatable {
    let label: String
    /// Wortanfänge in vereinfachter Schreibweise (siehe `ClubMatching.fold`).
    let terms: [String]
}

struct ClubSuggestion: Identifiable, Equatable {
    let club: Club
    let reason: String
    var id: String { club.id }
}

/// Ordnet bereits geladene Clubs auf dem Gerät: passende Vorschläge und Suchtreffer. Reine Anzeige, nichts wird übertragen.
enum ClubMatching {
    /// Klein, ohne Akzente und Umlautpunkte („Zündapp“ → „zundapp“).
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .lowercased().replacingOccurrences(of: "ß", with: "ss")
    }

    static func words(_ text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }

    // MARK: Vorschläge

    /// Erst das aktive Fahrzeug, dann die übrige Garage, dann die Fahrzeugarten aus dem Profil.
    static func topics(garage: [ScooterProfile], categories: [VehicleCategory]) -> [ClubTopic] {
        let ordered = garage.filter { $0.isSelected } + garage.filter { !$0.isSelected }
        var topics: [ClubTopic] = []
        // Gleiche Bezeichnung (Marke „Simson“, Fahrzeugart „Simson“): ein Thema mit allen Wörtern.
        func add(_ label: String, _ terms: [String]) {
            if let index = topics.firstIndex(where: { fold($0.label) == fold(label) }) {
                topics[index] = ClubTopic(label: topics[index].label, terms: topics[index].terms + terms)
            } else {
                topics.append(ClubTopic(label: label, terms: terms))
            }
        }
        for vehicle in ordered {
            let brand = vehicle.brand.trimmingCharacters(in: .whitespacesAndNewlines)
            let brandWord = words(brand).first ?? ""
            if brandWord.count >= 4 { add(brand, [brandWord]) }
        }
        for category in ordered.map({ $0.vehicleCategory }) + categories {
            let terms = Self.terms(for: category)
            if !terms.isEmpty { add(category.localizedLabel, terms) }
        }
        return topics
    }

    private static func terms(for category: VehicleCategory) -> [String] {
        switch category {
        case .simson: return ["simson", "schwalbe", "s50", "s51", "s53", "s70", "sr50", "kr51"]
        case .moped: return ["moped", "mofa", "mokick", "zweitakt"]
        case .eMotorcycle: return ["bike", "motorrad", "emotorrad", "surron", "talaria"]
        case .eScooter: return ["escooter", "scooter", "eroller"]
        case .eBike: return ["mountainbike", "mtb", "ebike", "fahrrad"]
        case .stuntScooter: return ["stunt", "tretroller"]
        case .car: return ["auto", "tuning"]
        case .zuendapp: return ["zundapp", "zuendapp"]
        case .hercules: return ["hercules"]
        case .kreidler: return ["kreidler"]
        case .honda: return ["honda"]
        case .other: return []
        }
    }

    /// Clubs, die zu einem Thema passen; ein Treffer im Namen zählt mehr als in der Beschreibung, der Heimatort hebt an.
    static func suggestions(from clubs: [Club], topics: [ClubTopic], homeCity: String, limit: Int = 8) -> [ClubSuggestion] {
        let town = fold(homeCity.trimmingCharacters(in: .whitespaces))
        var scored: [(score: Int, suggestion: ClubSuggestion)] = []
        for club in clubs {
            guard let match = bestTopic(for: club, topics: topics) else { continue }
            let isLocal = town.count >= 2 && fold(club.city).hasPrefix(town)
            var reason = featureText("Passt zu: ", "Matches: ") + match.label
            if isLocal { reason += " · " + club.city }
            scored.append((score: match.score + (isLocal ? 4 : 0), suggestion: ClubSuggestion(club: club, reason: reason)))
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.suggestion.club.memberCount != b.suggestion.club.memberCount { return a.suggestion.club.memberCount > b.suggestion.club.memberCount }
            return a.suggestion.id < b.suggestion.id
        }
        return scored.prefix(limit).map { $0.suggestion }
    }

    private static func bestTopic(for club: Club, topics: [ClubTopic]) -> (label: String, score: Int)? {
        let name = words(club.name), description = words(club.description)
        var inDescription: String?
        for topic in topics {
            if contains(name, topic.terms) { return (topic.label, 3) }
            if inDescription == nil, contains(description, topic.terms) { inDescription = topic.label }
        }
        if let inDescription { return (inDescription, 1) }
        return nil
    }

    private static func contains(_ words: [String], _ terms: [String]) -> Bool {
        words.contains { word in terms.contains { word.hasPrefix($0) } }
    }

    // MARK: Suche

    /// Alle Suchwörter müssen vorkommen (Name, Stadt oder Beschreibung); Treffer im Namen stehen oben.
    static func ranked(_ clubs: [Club], query: String) -> [Club] {
        let needles = words(query)
        guard !needles.isEmpty else { return [] }
        let whole = fold(query.trimmingCharacters(in: .whitespaces))
        var seen = Set<String>()
        var hits: [(rank: Int, club: Club)] = []
        for club in clubs where seen.insert(club.id).inserted {
            if let position = rank(club, needles: needles, whole: whole) { hits.append((rank: position, club: club)) }
        }
        hits.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.club.memberCount != b.club.memberCount { return a.club.memberCount > b.club.memberCount }
            return a.club.id < b.club.id
        }
        return hits.map { $0.club }
    }

    private static func rank(_ club: Club, needles: [String], whole: String) -> Int? {
        let name = fold(club.name)
        if name.hasPrefix(whole) { return 0 }
        if needles.allSatisfy({ name.contains($0) }) { return 1 }
        let place = name + " " + fold(club.city)
        if needles.allSatisfy({ place.contains($0) }) { return 2 }
        let everything = place + " " + fold(club.description)
        return needles.allSatisfy({ everything.contains($0) }) ? 3 : nil
    }
}
