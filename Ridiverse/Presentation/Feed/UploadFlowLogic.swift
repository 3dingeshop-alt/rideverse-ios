import Foundation

/// Die drei Schritte des Erstellen-Ablaufs (wie Android `UploadStep`): Auswahl, Beschreibung, Veröffentlichen.
enum UploadStep: Int, CaseIterable {
    case select = 1
    case details = 2
    case publish = 3
}

/// Fertiges Medium aus Kamera und Bearbeitung.
enum UploadPreset: Equatable {
    case video(URL)
    case image(Data)
    case text
}

/// Art des Beitrags.
enum UploadKind: String, CaseIterable, Identifiable {
    case video
    case image
    case text
    var id: String { rawValue }

    var title: String {
        switch self {
        case .video: return "Video"
        case .image: return featureText("Bild", "Image")
        case .text: return "Text"
        }
    }
}

/// Reine Regeln des Erstellen-Ablaufs ohne Oberfläche und Netz. Die Obergrenzen spiegeln den Server (`reserveShortUpload`,
/// `uploadShort`): Titel 1–80 Zeichen, höchstens 3 Hashtags. Entschieden wird am Ende immer vom Server.
enum UploadFlowLogic {
    static let titleLimit = 80
    static let maxHashtags = 3

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Verschiedene Hashtags (Groß-/Kleinschreibung egal), gezählt wie beim Hochladen.
    static func hashtagCount(_ text: String) -> Int {
        Set(text.matches(of: /#[\p{L}\p{N}_]+/).map { String($0.output).lowercased() }).count
    }

    /// Ab dem vierten Hashtag wird das „#“ entfernt; das Wort selbst bleibt stehen.
    static func limitingHashtags(_ text: String) -> String {
        var kept = Set<String>()
        var surplus: [String.Index] = []
        for match in text.matches(of: /#[\p{L}\p{N}_]+/) {
            let tag = String(match.output).lowercased()
            if kept.contains(tag) { continue }
            if kept.count < maxHashtags { kept.insert(tag) } else { surplus.append(match.range.lowerBound) }
        }
        var result = text
        // Von hinten, damit die vorderen Positionen gültig bleiben.
        for index in surplus.reversed() { result.remove(at: index) }
        return result
    }

    /// Schritt 1 → 2: Video und Bild brauchen eine Auswahl, Text nicht.
    static func canLeaveSelection(kind: UploadKind, hasVideo: Bool, hasImage: Bool, isLoadingMedia: Bool) -> Bool {
        if isLoadingMedia { return false }
        switch kind {
        case .video: return hasVideo
        case .image: return hasImage
        case .text: return true
        }
    }

    /// Ob der Titel bzw. Text für das Veröffentlichen genügt.
    static func captionIsValid(kind: UploadKind, caption: String) -> Bool {
        let text = trimmed(caption)
        switch kind {
        case .video: return !text.isEmpty && text.count <= titleLimit && hashtagCount(text) <= maxHashtags
        case .image: return hashtagCount(text) <= maxHashtags
        case .text: return !text.isEmpty && hashtagCount(text) <= maxHashtags
        }
    }

    /// Hinweistext unter dem Titelfeld, wenn der Titel (noch) nicht passt; `nil`, wenn alles in Ordnung ist.
    static func captionHint(kind: UploadKind, caption: String) -> String? {
        let text = trimmed(caption)
        guard kind == .video else {
            return hashtagCount(text) > maxHashtags ? featureText("Verwende höchstens drei Hashtags.", "Use at most three hashtags.") : nil
        }
        if text.isEmpty { return featureText("Ein Titel ist Pflicht.", "A title is required.") }
        if hashtagCount(text) > maxHashtags { return featureText("Verwende höchstens drei Hashtags.", "Use at most three hashtags.") }
        return nil
    }

    /// Video-Kontingent (ohne Sponsor): Plus hat kein Tageslimit; sonst muss mindestens ein Upload übrig sein.
    static func hasFreeVideoQuota(allowance: [String: Any]) -> Bool {
        if allowance.isEmpty { return false }
        if allowance.featureBool("isPlus") { return true }
        return allowance.featureNumber("remaining") > 0
    }
}
