import Foundation

/// Neue Zierplaketten für das Level im Profil. Reihenfolge und Kennungen wie `functions/rider-level-core.js`; ab welchem Level
/// eine Plakette frei ist, sagt allein der Server.
enum RiderPlate: String, CaseIterable, Identifiable {
    case steel, copper, chrome, enamel, carbon, neon, gold, aurora
    var id: String { rawValue }

    var title: String {
        switch self {
        case .steel: return featureText("Stahl", "Steel")
        case .copper: return featureText("Kupfer", "Copper")
        case .chrome: return featureText("Chrom", "Chrome")
        case .enamel: return featureText("Emaille", "Enamel")
        case .carbon: return "Carbon"
        case .neon: return "Neon"
        case .gold: return "Gold"
        case .aurora: return "Aurora"
        }
    }
}

/// Titel, die im Profil neben der Plakette stehen können.
enum RiderTitle: String, CaseIterable, Identifiable {
    case rookie, cruiser, tinkerer, explorer, captain, legend, veteran
    var id: String { rawValue }

    var title: String {
        switch self {
        case .rookie: return featureText("Neu dabei", "Rookie")
        case .cruiser: return "Cruiser"
        case .tinkerer: return featureText("Schrauber", "Tinkerer")
        case .explorer: return featureText("Entdecker", "Explorer")
        case .captain: return "Road Captain"
        case .legend: return featureText("Kiezlegende", "Local legend")
        case .veteran: return featureText("Urgestein", "Veteran")
        }
    }
}

/// Wofür es XP gibt. Unbekannte Kennungen (neuerer Server) werden ausgelassen.
enum RiderActionKind: String {
    case video, post, comment, ride, invite

    var title: String {
        switch self {
        case .video: return featureText("Video veröffentlichen", "Publish a video")
        case .post: return featureText("Beitrag posten", "Share a post")
        case .comment: return featureText("Bei anderen kommentieren", "Comment on others")
        case .ride: return featureText("An einem Tag fahren", "Ride on a day")
        case .invite: return featureText("Freund einladen", "Invite a friend")
        }
    }

    var icon: String {
        switch self {
        case .video: return "video.fill"
        case .post: return "photo.fill"
        case .comment: return "bubble.left.fill"
        case .ride: return "road.lanes"
        case .invite: return "person.badge.plus"
        }
    }
}

struct RiderAction: Identifiable, Equatable {
    let kind: RiderActionKind
    let xp: Int
    let perDay: Int
    let today: Int
    var id: String { kind.rawValue }
}

/// Öffentlich gezeigtes Fahrzeug. Enthält bewusst weder Notizen noch Kennzeichen.
struct PublicVehicle: Identifiable, Equatable {
    let id: String
    let name: String
    let subtitle: String
    let category: VehicleCategory
    let photoUrl: String?

    init(data: [String: Any]) {
        let nickname = data.string("nickname")
        let model = (data.string("brand") + " " + data.string("model")).trimmingCharacters(in: .whitespaces)
        id = data.string("id")
        category = VehicleCategory.decode(data)
        name = nickname.isEmpty ? model : nickname
        subtitle = nickname.isEmpty ? category.localizedLabel : model
        photoUrl = data.str("photoUrl")
    }
}

/// Was andere im Profil sehen dürfen (Server `getRiderProfile`).
struct RiderProfile: Equatable {
    /// `nil`, wenn die Person ihr Level nicht zeigen möchte.
    var level: Int?
    var plate: RiderPlate
    var title: RiderTitle?
    var vehicles: [PublicVehicle]
    var badgeIds: [String]
    var goalKm: Int?
    var weekKm: Int?
    var longestKm: Int
    var totalKm: Int
    var bestStreak: Int

    init(data: [String: Any]) {
        level = data.optInt("level")
        plate = RiderPlate(rawValue: data.string("plate")) ?? .steel
        title = RiderTitle(rawValue: data.string("title"))
        vehicles = data.featureRows("vehicles").map { PublicVehicle(data: $0) }
        badgeIds = data.strings("badges")
        let goal = data.featureRecord("goal")
        goalKm = goal.optInt("goalKm")
        weekKm = goal.optInt("weekKm")
        let records = data.featureRecord("records")
        longestKm = records.int("longestKm")
        totalKm = records.int("totalKm")
        bestStreak = records.int("bestStreak")
    }

    var hasShowcase: Bool { !vehicles.isEmpty || !badgeIds.isEmpty || goalKm != nil || totalKm > 0 }
}

/// Eine Station auf dem Weg nach oben: Ab diesem Level gibt es eine neue Farbe, einen neuen Titel oder beides.
struct RiderStep: Identifiable, Equatable {
    let level: Int
    /// `nil`, solange der Server die XP je Level noch nicht mitschickt.
    let xp: Int?
    let plate: RiderPlate?
    let title: RiderTitle?
    var id: Int { level }
}

/// Eigener Stand mit XP, Freischaltungen und Freigaben.
struct RiderOwn: Equatable {
    var xp: Int
    var level: Int
    var levelStart: Int
    /// `nil` auf dem höchsten Level.
    var levelEnd: Int?
    var showLevel: Bool
    var actions: [RiderAction]
    var plateLevels: [String: Int]
    var titleLevels: [String: Int]
    /// Level → XP, ab denen es beginnt (nur Level mit Freischaltung).
    var levelXp: [Int: Int]
    /// Beim Start des Level-Systems für frühere Beiträge gutgeschrieben.
    var earlierXp: Int
    var publicVehicleIds: Set<String>
    var sharesBadges: Bool
    var sharesGoal: Bool
    var sharesRecords: Bool

    init?(data: [String: Any], showLevel: Bool) {
        guard let level = data.optInt("level") else { return nil }
        self.level = level
        self.showLevel = showLevel
        xp = data.int("xp")
        levelStart = data.int("levelStart")
        levelEnd = data.optInt("levelEnd")
        actions = data.featureRows("actions").compactMap { row in
            guard let kind = RiderActionKind(rawValue: row.string("kind")) else { return nil }
            return RiderAction(kind: kind, xp: row.int("xp"), perDay: row.int("perDay"), today: row.int("today"))
        }
        plateLevels = Self.levels(data.featureRows("plates"))
        titleLevels = Self.levels(data.featureRows("titles"))
        var starts: [Int: Int] = [:]
        for row in data.featureRows("plates") + data.featureRows("titles") {
            if let start = row.optInt("xp") { starts[row.int("level")] = start }
        }
        levelXp = starts
        earlierXp = data.int("earlierXp")
        publicVehicleIds = Set(data.strings("publicVehicleIds"))
        sharesBadges = data.bool("sharesBadges")
        sharesGoal = data.bool("sharesGoal")
        sharesRecords = data.bool("sharesRecords")
    }

    private static func levels(_ rows: [[String: Any]]) -> [String: Int] {
        var result: [String: Int] = [:]
        for row in rows { result[row.string("id")] = row.int("level") }
        return result
    }

    var fraction: Double {
        guard let levelEnd, levelEnd > levelStart else { return 1 }
        return min(1, max(0, Double(xp - levelStart) / Double(levelEnd - levelStart)))
    }

    func isUnlocked(_ plate: RiderPlate) -> Bool { level >= (plateLevels[plate.rawValue] ?? Int.max) }
    func isUnlocked(_ title: RiderTitle) -> Bool { level >= (titleLevels[title.rawValue] ?? Int.max) }

    /// Alle Stationen, nach Level sortiert.
    var steps: [RiderStep] {
        var plates: [Int: RiderPlate] = [:]
        var titles: [Int: RiderTitle] = [:]
        for plate in RiderPlate.allCases {
            if let from = plateLevels[plate.rawValue] { plates[from] = plate }
        }
        for title in RiderTitle.allCases {
            if let from = titleLevels[title.rawValue] { titles[from] = title }
        }
        let levels = Set(plates.keys).union(titles.keys).sorted()
        return levels.map { RiderStep(level: $0, xp: levelXp[$0], plate: plates[$0], title: titles[$0]) }
    }
}
