import AVFoundation

/// Liest Antworten mit der besten auf dem iPhone installierten Stimme vor, ruhig und etwas tiefer als voreingestellt.
enum AiSpeech {
    static func utterance(_ text: String) -> AVSpeechUtterance {
        // Markdown-Zeichen nicht mitsprechen.
        let clean = text.replacingOccurrences(of: "[*#_`]+", with: "", options: .regularExpression)
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = voice(featureText("de-DE", "en-US"))
        utterance.pitchMultiplier = 0.94
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        return utterance
    }

    /// Premium vor „Erweitert“ vor Standard; bei gleicher Güte eine männliche Stimme.
    private static func voice(_ language: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == language && $0.quality.rawValue > 1 }
            .max { ($0.quality.rawValue, $0.gender == .male ? 1 : 0) < ($1.quality.rawValue, $1.gender == .male ? 1 : 0) }
            ?? AVSpeechSynthesisVoice(language: language)
    }
}
