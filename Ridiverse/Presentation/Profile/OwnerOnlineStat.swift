import SwiftUI
import FirebaseAuth
import FirebaseDatabase

@MainActor private final class OwnerOnlineCount: ObservableObject {
    @Published private(set) var count: Int64?
    private var epoch = 0
    private var readingEpoch = 0
    private var connectionReference: DatabaseReference?
    private var connectionHandle: DatabaseHandle?
    private var countReference: DatabaseReference?
    private var countHandle: DatabaseHandle?

    func start(uid: String) {
        stop()
        guard uid == OnlinePresenceConfiguration.ownerUID,
              Auth.auth().currentUser?.uid == uid else { return }
        let current = epoch
        let reference = IOSOnlinePresence.shared.database.reference(withPath: ".info/connected")
        connectionReference = reference
        connectionHandle = reference.observe(.value) { [weak self] snapshot in
            let online = snapshot.value as? Bool == true
            Task { @MainActor in
                guard let self, self.epoch == current, Auth.auth().currentUser?.uid == uid else { return }
                self.clearCount()
                guard online else { return }
                let reading = self.readingEpoch
                let counter = IOSOnlinePresence.shared.database.reference(withPath: "iosConnections")
                self.countReference = counter
                self.countHandle = counter.observe(.value, with: { [weak self] snapshot in
                    let uniqueAccounts = Int64(snapshot.childrenCount)
                    Task { @MainActor in
                        guard let self, self.epoch == current, self.readingEpoch == reading, Auth.auth().currentUser?.uid == uid else { return }
                        self.count = uniqueAccounts
                    }
                }, withCancel: { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.epoch == current, self.readingEpoch == reading else { return }
                        self.count = nil
                    }
                })
            }
        }
    }
    func stop() {
        epoch += 1
        if let connectionReference, let connectionHandle { connectionReference.removeObserver(withHandle: connectionHandle) }
        connectionReference = nil
        connectionHandle = nil
        clearCount()
    }
    private func clearCount() {
        readingEpoch += 1
        if let countReference, let countHandle { countReference.removeObserver(withHandle: countHandle) }
        countReference = nil
        countHandle = nil
        count = nil
    }
}

@MainActor struct OwnerOnlineStat: View {
    let uid: String
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = OwnerOnlineCount()
    @State private var showExplanation = false

    var body: some View {
        Group {
            if uid == OnlinePresenceConfiguration.ownerUID {
                Button { showExplanation = true } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.count.map(String.init) ?? "—")
                            .font(.system(size: 20, weight: .bold)).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Online · iOS", "Online · iOS"))
                            .font(.subheadline).foregroundColor(AppColor.textSecondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(featureText("Aktuell online auf iOS", "Currently online on iOS"))
                .accessibilityValue(model.count.map(String.init) ?? featureText("Nicht verbunden", "Not connected"))
                .task(id: "\(uid)-\(phase)") {
                    if phase == .active { model.start(uid: uid) } else { model.stop() }
                }
                .onDisappear { model.stop() }
                .alert(featureText("Online auf iOS", "Online on iOS"), isPresented: $showExplanation) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(featureText("Gezählt werden angemeldete Nutzer aktualisierter iOS-Versionen, deren App gerade im Vordergrund mit dem Server verbunden ist. Mehrere Geräte eines Kontos zählen einmal. Bei Netzabbruch kann die Offline-Erkennung kurz dauern. Android und ältere Versionen sind nicht enthalten.", "Counts signed-in users on updated iOS versions whose app is connected in the foreground. Multiple devices on one account count once. Detecting a lost connection can take a moment. Android and older versions are not included."))
                }
            }
        }
    }
}
