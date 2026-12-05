import SwiftUI

/// Sprachwahl in der App: wie das Handy, Deutsch oder Englisch. Gerätelokal.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, german, english

    static let storageKey = "rideverse.language"
    var id: String { rawValue }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    var title: String {
        switch self {
        case .system: return featureText("Wie das Handy", "Same as phone")
        case .german: return "Deutsch"
        case .english: return "English"
        }
    }

    /// Speichert die Wahl; iOS übernimmt die Sprache vollständig beim nächsten Start der App.
    func apply() {
        let defaults = UserDefaults.standard
        defaults.set(rawValue, forKey: Self.storageKey)
        switch self {
        case .system: defaults.removeObject(forKey: "AppleLanguages")
        case .german: defaults.set(["de"], forKey: "AppleLanguages")
        case .english: defaults.set(["en"], forKey: "AppleLanguages")
        }
    }
}

/// Alarmdurchsage: deutsch bei deutscher Sprache, sonst englisch.
enum AlarmVoice {
    static var incoming: String {
        let language = Locale.preferredLanguages.first ?? "en"
        return language.hasPrefix("de") ? "rideverse-incoming" : "rideverse-incoming-en"
    }
}

/// Zeile im Menü unter „Darstellung“.
struct AppLanguageRow: View {
    @AppStorage(AppLanguage.storageKey) private var raw = AppLanguage.system.rawValue
    @State private var showRestart = false

    var body: some View {
        HStack {
            Label(featureText("Sprache", "Language"), systemImage: "globe").foregroundColor(AppColor.textPrimary)
            Spacer()
            Picker(featureText("Sprache", "Language"), selection: $raw) {
                ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.s)
        .onChange(of: raw) { value in
            (AppLanguage(rawValue: value) ?? .system).apply()
            showRestart = true
        }
        .alert(featureText("Sprache geändert", "Language changed"), isPresented: $showRestart) {
            Button("OK") {}
        } message: {
            Text(featureText("Schließe die App ganz und öffne sie neu, damit alles umgestellt ist.", "Close the app completely and reopen it to apply everything."))
        }
    }
}
