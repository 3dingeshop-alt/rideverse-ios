import Foundation

/// Firestore-Dokument: users/{uid}. Spiegelt data/model/User.kt. Manuelles Dictionary-Mapping
/// statt Codable/@DocumentID, damit das Modell unabhängig von der jeweiligen
/// FirebaseFirestoreSwift-Codable-API-Version bleibt und fehlende Felder exakt wie auf Android
/// (Kotlin-Default-Parameter) auf einen Default zurückfallen, statt den ganzen Decode fehlschlagen
/// zu lassen.
struct User: Identifiable, Equatable {
    var uid: String
    var displayName:String = ""
    var displayNameChangedAtEpochMillis:Int64? = nil
    var profileBadges:[ProfileBadge]=[]
    var username: String
    var usernameLower: String
    /// Vom Server gesetzter Zeitpunkt der letzten Namensänderung (Cooldown: 14 Tage).
    var usernameChangedAtEpochMillis: Int64?
    var email: String
    var birthDateEpochDay: Int64
    var ageMode: AgeMode
    /// Mehrfachauswahl möglich. Leer = noch nicht gewählt (siehe User.kt-Kommentar: Altnutzer
    /// werden bewusst NICHT automatisch auf eine Kategorie gesetzt).
    var vehicleCategories: [VehicleCategory]
    var isPlus: Bool
    /// Earned creator access for videos up to 120 seconds; not a purchase or subscription.
    var longVideoEligible: Bool = false
    var role: UserRole
    var greenBadgeUntilEpochMillis: Int64 = 0
    var isVerified: Bool
    var avatarUrl: String?
    /// Profilbanner (wie bei TikTok/Instagram) – oben auf dem eigenen Profil, optional.
    var bannerUrl: String?
    /// Kurzbeschreibung („Bio“), bis 150 Zeichen; schreibt der Nutzer selbst in sein users-Dokument.
    var bio: String = ""
    /// Zeitpunkt, an dem das Einführungsfenster zum Adventskalender bestätigt wurde (kontoweit, auch auf anderen Geräten).
    var adventIntroV2SeenAt: Double?
    var isBanned: Bool
    var banReason: String = ""
    var banExpiresAtEpochMillis: Int64 = 0
    var fcmToken: String?
    var followerCount: Int64
    var followingCount: Int64
    var createdAtEpochMillis: Int64
    var followListVisibility: String = "EVERYONE"
    var chatRequestsPrivacy: String = "EVERYONE"
    /// Vom Admin ernannter Moderator (nur serverseitig setzbar, wird nie vom Client geschrieben):
    /// Zugriff auf "Gemeldete Inhalte", aber keine Kontosperren.
    var isModerator: Bool = false
    /// Admin oder Moderator.
    var canModerateReports: Bool { role == .admin || isModerator }

    /// Vom Server aus Google Play übernommen (nur Anzeige).
    var plusExpiresAtEpochMillis: Int64? = nil
    var plusAutoRenewing: Bool = false

    var id: String { uid }

    init(
        uid: String = "",
        username: String = "",
        usernameLower: String = "",
        usernameChangedAtEpochMillis: Int64? = nil,
        email: String = "",
        birthDateEpochDay: Int64 = 0,
        ageMode: AgeMode = .select,
        vehicleCategories: [VehicleCategory] = [],
        isPlus: Bool = false,
        role: UserRole = .member,
        isVerified: Bool = false,
        avatarUrl: String? = nil,
        bannerUrl: String? = nil,
        isBanned: Bool = false,
        fcmToken: String? = nil,
        followerCount: Int64 = 0,
        followingCount: Int64 = 0,
        createdAtEpochMillis: Int64 = 0
    ) {
        self.uid = uid
        self.username = username
        self.usernameLower = usernameLower
        self.usernameChangedAtEpochMillis = usernameChangedAtEpochMillis
        self.email = email
        self.birthDateEpochDay = birthDateEpochDay
        self.ageMode = ageMode
        self.vehicleCategories = vehicleCategories
        self.isPlus = isPlus
        self.role = role
        self.isVerified = isVerified
        self.avatarUrl = avatarUrl
        self.bannerUrl = bannerUrl
        self.isBanned = isBanned
        self.fcmToken = fcmToken
        self.followerCount = followerCount
        self.followingCount = followingCount
        self.createdAtEpochMillis = createdAtEpochMillis
    }

    init(uid: String, data: [String: Any]) {
        self.uid = uid
        self.username = data["username"] as? String ?? ""
        self.banReason = data["banReason"] as? String ?? ""
        self.banExpiresAtEpochMillis = (data["banExpiresAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        self.displayName=data["displayName"] as? String ?? self.username
        self.displayNameChangedAtEpochMillis=(data["displayNameChangedAtEpochMillis"] as? NSNumber)?.int64Value
        self.profileBadges=(data["profileBadges"] as? [[String:Any]] ?? []).map {ProfileBadge(id:$0["id"] as? String ?? "",name:$0["name"] as? String ?? "",imageUrl:$0["imageUrl"] as? String ?? "")}
        self.usernameLower = data["usernameLower"] as? String ?? ""
        self.usernameChangedAtEpochMillis = (data["usernameChangedAtEpochMillis"] as? NSNumber)?.int64Value
        self.email = data["email"] as? String ?? ""
        self.birthDateEpochDay = (data["birthDateEpochDay"] as? NSNumber)?.int64Value ?? 0
        self.ageMode = AgeMode(rawValue: data["ageMode"] as? String ?? "") ?? .select
        let wireCategories=(data["vehicleCategories"] as? [String] ?? []).compactMap { VehicleCategory(rawValue:$0) }
        let categoryDetails=(data["vehicleCategoryDetails"] as? [String] ?? []).compactMap { VehicleCategory(rawValue:$0) }
        self.vehicleCategories=wireCategories.flatMap { category -> [VehicleCategory] in
            let matching=categoryDetails.filter { $0.wireValue==category.rawValue }
            return matching.isEmpty ? [category] : matching
        }
        self.isPlus = data["isPlus"] as? Bool ?? false
        self.longVideoEligible = data["longVideoEligible"] as? Bool ?? false
        self.plusExpiresAtEpochMillis = (data["plusExpiresAtEpochMillis"] as? NSNumber)?.int64Value
        self.plusAutoRenewing = data["plusAutoRenewing"] as? Bool ?? false
        self.role = UserRole(rawValue: data["role"] as? String ?? "") ?? .member
        self.isVerified = data["isVerified"] as? Bool ?? false
        self.greenBadgeUntilEpochMillis = (data["greenBadgeUntilEpochMillis"] as? NSNumber)?.int64Value ?? 0
        self.avatarUrl = data["avatarUrl"] as? String
        self.bannerUrl = data["bannerUrl"] as? String
        self.bio = data["bio"] as? String ?? ""
        self.adventIntroV2SeenAt = (data["adventIntroV2SeenAt"] as? NSNumber)?.doubleValue
        self.isBanned = data["isBanned"] as? Bool ?? false
        self.isModerator = data["isModerator"] as? Bool ?? false
        self.fcmToken = data["fcmToken"] as? String
        self.followerCount = (data["followerCount"] as? NSNumber)?.int64Value ?? 0
        self.followingCount = (data["followingCount"] as? NSNumber)?.int64Value ?? 0
        self.createdAtEpochMillis = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        self.followListVisibility = data["followListVisibility"] as? String ?? "EVERYONE"
        self.chatRequestsPrivacy = data["chatRequestsPrivacy"] as? String ?? "EVERYONE"
    }

    var asFirestoreData: [String: Any] {
        [
            "username": username,
            "usernameLower": usernameLower,
            "email": email,
            "birthDateEpochDay": birthDateEpochDay,
            "ageMode": ageMode.rawValue,
            "vehicleCategories": Array(Set(vehicleCategories.map { $0.wireValue })),
            "vehicleCategoryDetails": vehicleCategories.map { $0.rawValue },
            "isPlus": isPlus,
            "role": role.rawValue,
            "isVerified": isVerified,
            "avatarUrl": avatarUrl ?? NSNull(),
            "bannerUrl": bannerUrl ?? NSNull(),
            "isBanned": isBanned,
            "fcmToken": fcmToken ?? NSNull(),
            "followerCount": followerCount,
            "followingCount": followingCount,
            "createdAtEpochMillis": createdAtEpochMillis,
            "followListVisibility": followListVisibility,
            "chatRequestsPrivacy": chatRequestsPrivacy,
        ]
    }
}

struct ProfileBadge:Identifiable,Equatable {let id:String;let name:String;let imageUrl:String;var kind:String="COMMUNITY"}
