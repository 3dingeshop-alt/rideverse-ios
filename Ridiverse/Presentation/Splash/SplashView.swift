import SwiftUI

@MainActor final class StartupReadiness: ObservableObject {
    static let shared=StartupReadiness()
    @Published var ready=false
}

/// Kurze, tonlose und vollständig native Startmarke – identisch zur Android-Version.
struct SplashView: View {
    let contentReady:Bool
    let onFinished:()->Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var logoVisible=false
    @State private var versionVisible=false
    @State private var minimumElapsed=false
    @State private var didFinish=false
    /// Einmal je Kaltstart festgelegt: an Silvester und Neujahr ersetzt der Jahreswechsel die Startmarke.
    @State private var newYearDay=NewYearSplashSchedule.day(for:Date())

    /// Angezeigter Stand aus `RVDisplayVersion` („V15.1“). Ohne den Schlüssel nur die Hauptversion („0.15.3“ → „V15“);
    /// die dritte Stelle der Bundle-Version braucht Apple für neue Uploads.
    static var versionLabel: String {
        if let shown = Bundle.main.infoDictionary?["RVDisplayVersion"] as? String, !shown.isEmpty { return "V" + shown }
        let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let parts = raw.split(separator: ".")
        if parts.count >= 2, parts[0] == "0" { return "V" + parts[1] }
        return raw.isEmpty ? "" : "V" + raw
    }

    var body:some View {
        if let day=newYearDay {
            NewYearSplashView(day:day,onFinished:{ finish() })
        } else {
            startMark
        }
    }

    private var startMark:some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing:10) {
                Image("SplashMark").resizable().scaledToFit().frame(width:118,height:118)
                    .opacity(logoVisible ? 1:0).scaleEffect(logoVisible ? 1:0.82)
                // V3: echte Version aus dem App-Paket (0.13.6 → „V13.6“) statt fest eingetragenem Text.
                Text(Self.versionLabel).font(.system(size:15,weight:.semibold,design:.rounded)).kerning(2.2)
                    .foregroundStyle(.white).opacity(versionVisible ? 1:0).scaleEffect(versionVisible ? 1:0.88)
            }
            VStack(spacing:2) {
                Spacer()
                Text("from").font(.system(size:12)).kerning(1.1).foregroundStyle(Color(white:0.47))
                Text("Celly Studio").font(.system(size:14,weight:.medium)).foregroundStyle(Color(white:0.9))
            }.padding(.bottom,34)
        }
        .environment(\.colorScheme,.dark)
        .task {
            if reducedMotion {logoVisible=true;versionVisible=true}
            else {
                withAnimation(.easeOut(duration:0.28)){logoVisible=true}
                try? await Task.sleep(nanoseconds:170_000_000)
                withAnimation(.easeOut(duration:0.18)){versionVisible=true}
            }
            try? await Task.sleep(nanoseconds:800_000_000)
            minimumElapsed=true
            finishIfReady()
            if !contentReady {
                try? await Task.sleep(nanoseconds:1_500_000_000)
                finish()
            }
        }
        .onChange(of:contentReady){_ in finishIfReady()}
    }

    private func finishIfReady(){if minimumElapsed && contentReady {finish()}}
    private func finish(){guard !didFinish else{return};didFinish=true;onFinished()}
}
