import SwiftUI
import FirebaseFunctions
import FirebaseAuth

@MainActor final class SuspensionNotice: ObservableObject {
    static let shared = SuspensionNotice()
    @Published var user: User?
    func show(_ user: User) { self.user = user }
}
struct SuspensionNoticeView: View {
    let user: User
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                AccountStatusCard()
                if user.banExpiresAtEpochMillis > 0 {
                    Text(featureText("Vorgesehenes Ende: ", "Scheduled end: ") + Date(timeIntervalSince1970: Double(user.banExpiresAtEpochMillis) / 1000).formatted(date: .abbreviated, time: .shortened))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                Link(featureText("Per E-Mail schreiben", "Contact by email"), destination: URL(string: "mailto:cellystudioapps@gmail.com")!)
                Button(featureText("Zur Anmeldung", "Back to sign-in")) {
                    try? Auth.auth().signOut()
                    SuspensionNotice.shared.user = nil
                }
            }
            .padding(RVSpacing.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RVBackdrop())
    }
}
struct SuspensionEditorView: View {
    let uid: String
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 24
    @State private var reason = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Form {
            Picker(featureText("Dauer", "Duration"),selection:$hours) { Text("1 h").tag(1);Text("24 h").tag(24);Text("7 Tage / days").tag(168);Text(featureText("Unbefristet", "Indefinite")).tag(0) }
            TextField(featureText("Begründung für den Nutzer", "Reason shown to the user"),text:$reason,axis:.vertical)
            if let error { Text(error).foregroundColor(AppColor.error) }
            Button(featureText("Sperre bestätigen", "Confirm suspension")) {
                busy = true
                Task { defer { busy = false }; do { _ = try await Functions.functions(region:"europe-west3").httpsCallable("setAccountSuspension").call(["uid":uid,"hours":hours,"reason":reason]); dismiss() } catch { self.error = error.localizedDescription } }
            }.disabled(busy || reason.trimmingCharacters(in:.whitespacesAndNewlines).count<5)
        }.navigationTitle(featureText("Kontosperre", "Account suspension"))
    }
}
