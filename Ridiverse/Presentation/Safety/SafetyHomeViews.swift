import SwiftUI
import MapKit
import CoreLocation
import FirebaseFunctions

// MARK: - SOS-Auslöser

/// SOS: 3 Sekunden gedrückt halten (Fortschrittsring) ODER kurz antippen und bestätigen.
/// Ein einzelner Tipp löst nie direkt einen Alarm aus.
struct SosHoldButton: View {
    let enabled: Bool
    let onTrigger: () -> Void
    let onTapToConfirm: () -> Void
    @State private var progress: Double = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var pressStart: TimeInterval?
    @State private var triggeredForPress = false
    @State private var breathing = false
    private let holdSeconds = 3.0

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                // V2-Optik: weiches, atmendes Leuchten hinter dem Knopf und leichtes Einfedern beim Halten (nur Darstellung).
                if enabled {
                    Circle().fill(AppColor.signal.opacity(breathing ? 0.26 : 0.08))
                }
                Circle().stroke(AppColor.textSecondary.opacity(0.18), lineWidth: 10)
                Circle().trim(from: 0, to: progress).stroke(AppColor.textPrimary, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                Circle().fill(enabled ? AnyShapeStyle(AppColor.signalGradient) : AnyShapeStyle(AppColor.surfaceElevated))
                    .overlay(Circle().stroke(Color.white.opacity(enabled ? 0.28 : 0.08), lineWidth: 1))
                    .padding(18)
                    .scaleEffect(progress > 0 ? 0.95 : 1)
                    .animation(RVMotion.press, value: progress > 0)
                VStack(spacing: 2) {
                    Text("SOS").font(.system(size: 44, weight: .black)).foregroundColor(.white)
                    Text(progress > 0 ? "\(Int(ceil((1 - progress) * holdSeconds))) s" : featureText("Halten", "Hold"))
                        .font(.subheadline).foregroundColor(.white.opacity(0.85))
                }
            }
            .frame(width: 196, height: 196)
            .onAppear { withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { breathing = true } }
            .contentShape(Circle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if enabled && pressStart == nil && !triggeredForPress { beginHold() } }
                    .onEnded { _ in endHold() }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(featureText("SOS – 3 Sekunden halten oder antippen und bestätigen", "SOS – hold for 3 seconds or tap and confirm"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { onTapToConfirm() } }
            Text(featureText("3 Sekunden gedrückt halten – oder antippen und bestätigen.", "Hold for 3 seconds – or tap and confirm."))
                .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .onDisappear { holdTask?.cancel(); holdTask = nil; pressStart = nil; progress = 0; triggeredForPress = false }
    }

    private func beginHold() {
        pressStart = ProcessInfo.processInfo.systemUptime
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        holdTask = Task { @MainActor in
            while !Task.isCancelled, let start = pressStart {
                progress = min(1, (ProcessInfo.processInfo.systemUptime - start) / holdSeconds)
                if progress >= 1 {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    triggeredForPress = true; pressStart = nil; progress = 0
                    onTrigger()
                    return
                }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }

    private func endHold() {
        holdTask?.cancel(); holdTask = nil
        if !triggeredForPress, let start = pressStart, ProcessInfo.processInfo.systemUptime - start < 0.4 { onTapToConfirm() }
        pressStart = nil; progress = 0; triggeredForPress = false
    }
}

// MARK: - Countdown-Vollbild

/// Vollbild vor dem Absenden: große Restzeit (der Alarmton läuft über CountdownAudio) und eine
/// sehr große Abbrechen-Schaltfläche.
struct SosCountdownOverlay: View {
    let endsAt: Date
    let isFall: Bool
    let onCancel: () -> Void
    @ObservedObject private var ride = RideSafetyMonitor.shared
    /// Gesamtdauer beim Einblenden – nur für den Fortschrittsring.
    @State private var totalSeconds: TimeInterval = 0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.227, green: 0.043, blue: 0.071), Color(red: 0.071, green: 0.020, blue: 0.039)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack {
                VStack(spacing: 12) {
                    Text(isFall ? featureText("Möglicher Sturz erkannt", "Possible fall detected") : featureText("SOS ausgelöst", "SOS triggered"))
                        .font(.title2.bold()).foregroundColor(.white).multilineTextAlignment(.center)
                    Text(featureText("Deine Notfallkontakte werden benachrichtigt in", "Your emergency contacts will be notified in"))
                        .foregroundColor(.white.opacity(0.8)).multilineTextAlignment(.center)
                    // V2: Restzeit als Ring um die Zahl (nur Darstellung; die Frist kommt unverändert vom Server).
                    TimelineView(.periodic(from: .now, by: 0.25)) { context in
                        let left = max(0, endsAt.timeIntervalSince(context.date))
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.14), lineWidth: 8)
                            Circle().trim(from: 0, to: totalSeconds > 0 ? min(1, left / totalSeconds) : 0)
                                .stroke(Color.white, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                            Text("\(Int(ceil(left)))")
                                .font(.system(size: 96, weight: .black)).foregroundColor(.white).monospacedDigit()
                        }
                        .frame(width: 220, height: 220)
                    }
                    Text(featureText("Sekunden", "seconds")).font(.headline).foregroundColor(.white.opacity(0.8))
                    if ride.repeatWarning { Text(featureText("Mehrere SOS-Auslösungen in zehn Minuten. Bitte Fehlalarme abbrechen. Deine Hilfsfunktion bleibt verfügbar.", "Multiple SOS activations in ten minutes. Cancel false alarms. Your safety feature remains available.")).font(.footnote).foregroundColor(.white).multilineTextAlignment(.center) }
                    // Ehrlicher Übermittlungsstand: „registriert“ erst, wenn der Server den Alarm bestätigt hat.
                    switch ride.delivery {
                    case "CONFIRMED": Text(featureText("Beim Server registriert – Kontakte werden nach dem Countdown benachrichtigt.", "Registered on the server – contacts are notified after the countdown.")).font(.subheadline).foregroundColor(Color(red: 0.72, green: 0.96, blue: 0.75)).multilineTextAlignment(.center)
                    case "RETRYING": Text(featureText("Keine Verbindung – SOS ist noch NICHT beim Server. Wiederholung läuft. Bei Gefahr 112 rufen.", "No connection – SOS is NOT on the server yet. Retrying. Call emergency services if in danger.")).font(.subheadline).foregroundColor(Color(red: 1, green: 0.82, blue: 0.48)).multilineTextAlignment(.center)
                    case "PENDING": Text(featureText("Wird an den Server übermittelt …", "Submitting to the server …")).font(.subheadline).foregroundColor(.white.opacity(0.8)).multilineTextAlignment(.center)
                    default: EmptyView()
                    }
                }
                .padding(.top, 40)
                Spacer()
                Button(action: onCancel) {
                    VStack(spacing: 4) {
                        Text(featureText("ABBRECHEN", "CANCEL")).font(.system(size: 34, weight: .black))
                        Text(featureText("Mir geht’s gut", "I am safe")).font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 132)
                    .foregroundColor(Color(red: 0.165, green: 0.027, blue: 0.027))
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
                .accessibilityLabel(featureText("Abbrechen, mir geht’s gut", "Cancel, I am safe"))
            }
            .padding(24)
        }
        .onAppear { totalSeconds = max(1, endsAt.timeIntervalSinceNow) }
        .interactiveDismissDisabled()
    }
}

/// Wer hat mit "Ich kümmere mich" reagiert?
struct CaretakerStatusView: View {
    let incident: [String: Any]
    var body: some View {
        let labels = (incident["caretakers"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
        if !labels.isEmpty {
            Text(featureText("Kümmert sich: ", "Taking care: ") + labels.joined(separator: ", "))
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColor.pulse.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

// MARK: - Freunde-Karte

struct FriendPin: Identifiable {
    let id: String
    let username: String
    let coordinate: CLLocationCoordinate2D
    let capturedAt: Double
}

@MainActor
final class FriendsMapModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var friends: [FriendPin] = []
    @Published var friendCount = 0
    @Published var myExpiresAt: Double = 0
    @Published var busy = false
    @Published var message: String?
    private let functions = Functions.functions(region: "europe-west3")
    private let manager = CLLocationManager()
    private var pendingDuration: Int?
    private var oneShotContinuation: CheckedContinuation<CLLocation?, Never>?

    var sharing: Bool { myExpiresAt > Date().timeIntervalSince1970 * 1000 }

    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyHundredMeters }

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func load() async {
        do {
            let result = try await call("getFriendLocations")
            friends = (result["friends"] as? [[String: Any]] ?? []).compactMap { row in
                guard let lat = (row["latitude"] as? NSNumber)?.doubleValue, let lon = (row["longitude"] as? NSNumber)?.doubleValue else { return nil }
                return FriendPin(id: row["uid"] as? String ?? UUID().uuidString, username: row["username"] as? String ?? "",
                                 coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), capturedAt: (row["capturedAt"] as? NSNumber)?.doubleValue ?? 0)
            }
            friendCount = (result["friendCount"] as? NSNumber)?.intValue ?? 0
            myExpiresAt = ((result["myShare"] as? [String: Any])?["expiresAt"] as? NSNumber)?.doubleValue ?? 0
        } catch { message = error.localizedDescription }
    }

    private func currentLocation() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization(); try? await Task.sleep(nanoseconds: 1_500_000_000) }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else { return nil }
        return await withCheckedContinuation { continuation in
            oneShotContinuation = continuation
            manager.requestLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in oneShotContinuation?.resume(returning: locations.last); oneShotContinuation = nil }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in oneShotContinuation?.resume(returning: nil); oneShotContinuation = nil }
    }

    private func payload(_ location: CLLocation) -> [String: Any] {
        ["latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
         "accuracy": min(200, max(0, location.horizontalAccuracy)), "capturedAt": location.timestamp.timeIntervalSince1970 * 1000]
    }

    func start(durationMinutes: Int) async {
        busy = true; message = nil; defer { busy = false }
        guard let location = await currentLocation() else {
            message = featureText("Ohne Standortberechtigung kann nichts freigegeben werden.", "Nothing can be shared without location permission."); return
        }
        do {
            let result = try await call("shareFriendLocation", ["location": payload(location), "durationMinutes": durationMinutes])
            myExpiresAt = (result["expiresAt"] as? NSNumber)?.doubleValue ?? 0
            await load()
        } catch { message = error.localizedDescription }
    }

    func update() async {
        guard sharing, let location = await currentLocation() else { return }
        _ = try? await call("shareFriendLocation", ["location": payload(location)])
    }

    func stop() async {
        busy = true; defer { busy = false }
        do { _ = try await call("stopFriendLocation"); myExpiresAt = 0; await load() } catch { message = error.localizedDescription }
    }
}

/// Freunde-Karte: nur bestätigte Freunde (gegenseitiges Folgen), nur nach bewusster, zeitlich
/// begrenzter Freigabe; standardmäßig unsichtbar.
struct FriendsMapView: View {
    @StateObject private var model = FriendsMapModel()
    @State private var duration = 60
    @State private var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.1, longitude: 10.4), span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8))

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BetaBadge()
                FriendsManageView()
                Text(featureText("Nur bestätigte Freunde (beide haben die Freundschaft angenommen) sehen deinen Standort – und nur, wenn du ihn bewusst für eine begrenzte Zeit freigibst. Standardmäßig bist du unsichtbar.", "Only confirmed friends (both agreed to the friendship) can see your location – and only when you deliberately share it for a limited time. By default you are invisible."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                Map(coordinateRegion: $region, annotationItems: model.friends) { friend in
                    MapAnnotation(coordinate: friend.coordinate) {
                        VStack(spacing: 2) {
                            Image(systemName: "person.circle.fill").font(.title).foregroundColor(AppColor.accent)
                            Text("@" + friend.username).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2).background(Color.black.opacity(0.6), in: Capsule()).foregroundColor(.white)
                        }
                    }
                }
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if model.friends.isEmpty {
                    Text(model.friendCount == 0 ? featureText("Noch keine bestätigten Freunde. Sende auf einem Profil „Freund hinzufügen“ – die Person muss zustimmen.", "No confirmed friends yet. Follow each other to see each other here.")
                         : featureText("Gerade teilt kein Freund seinen Standort.", "No friend is sharing their location right now."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                ForEach(model.friends) { friend in
                    HStack {
                        Text("@" + friend.username).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(Date(timeIntervalSince1970: friend.capturedAt / 1000), style: .relative).font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                }
                Divider().overlay(AppColor.separator)
                if model.sharing {
                    Text(featureText("Sichtbar für deine Freunde bis ", "Visible to your friends until ") + Date(timeIntervalSince1970: model.myExpiresAt / 1000).formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                    Text(featureText("Die Position wird aktualisiert, solange dieser Bildschirm geöffnet ist. Danach bleibt die letzte Position bis zum Ablauf sichtbar.", "Your position updates while this screen is open. Afterwards the last position stays visible until the share expires."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                    Button(featureText("Freigabe jetzt beenden", "Stop sharing now")) { Task { await model.stop() } }
                        .buttonStyle(SafetyPrimaryStyle(danger: true)).disabled(model.busy)
                } else {
                    Text(featureText("Du bist unsichtbar.", "You are invisible.")).font(.subheadline.weight(.semibold))
                    Picker("", selection: $duration) {
                        Text("15 min").tag(15); Text("1 h").tag(60); Text("4 h").tag(240)
                    }.pickerStyle(.segmented)
                    Button(featureText("Standort für Freunde freigeben", "Share location with friends")) { Task { await model.start(durationMinutes: duration) } }
                        .buttonStyle(SafetyPrimaryStyle()).disabled(model.busy)
                }
                if let message = model.message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
            }
            .padding(20)
        }
        .background(AppColor.background)
        .foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Freunde-Karte", "Friends map"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task {
            await model.load(); fit()
            while !Task.isCancelled {
                // Alle 10 s aktualisieren (kürzeste Zeit, die der Server zwischen zwei Positionsmeldungen zulässt).
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                await model.update(); await model.load()
            }
        }
        .onChange(of: model.friends.count) { _ in fit() }
    }

    private func fit() {
        guard !model.friends.isEmpty else { return }
        let lats = model.friends.map(\.coordinate.latitude), lons = model.friends.map(\.coordinate.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: max(0.02, (lats.max()! - lats.min()!) * 1.6), longitudeDelta: max(0.02, (lons.max()! - lons.min()!) * 1.6)))
    }
}
