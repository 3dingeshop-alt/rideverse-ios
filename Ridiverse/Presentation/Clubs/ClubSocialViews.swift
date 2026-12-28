import SwiftUI
import CoreLocation
import FirebaseFunctions

/// Club-Chat, Ausfahrten und Einladen per QR (Server: `club-social.js`). Alles läuft über Server-Funktionen.
@MainActor final class ClubSocialModel: ObservableObject {
    @Published var messages: [[String: Any]] = []
    @Published var rides: [[String: Any]] = []
    @Published var error: String?
    @Published var busy = false
    /// Nachrichten, die noch unterwegs sind oder nicht gesendet werden konnten.
    @Published var outbox: [ChatOutgoing] = []
    /// Zusagen, die schon angezeigt, aber noch nicht vom Server bestätigt sind (Ausfahrt → dabei).
    @Published var rideAnswers: [String: Bool] = [:]
    private var sendChain: Task<Void, Never>?
    /// Meldung des letzten fehlgeschlagenen Ladens; verschwindet, sobald es wieder klappt.
    private var loadError: String?
    let clubId: String
    private let functions = Functions.functions(region: "europe-west3")
    init(clubId: String) { self.clubId = clubId }

    @discardableResult func call(_ name: String, _ values: [String: Any] = [:]) async throws -> [String: Any] {
        var data = values
        data["clubId"] = clubId
        return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    @discardableResult func perform(_ action: () async throws -> Void) async -> Bool {
        busy = true; defer { busy = false }
        do { try await action(); error = nil; return true } catch { self.error = error.clubMessage; return false }
    }

    func loadMessages() async {
        do { messages = try await call("listClubMessages").featureRows("messages"); clearLoadError() } catch { noteLoadError(error) }
    }

    /// Nacheinander senden, damit die Reihenfolge stimmt.
    func enqueue(_ item: ChatOutgoing) {
        if let index = outbox.firstIndex(where: { $0.id == item.id }) { outbox[index].failed = false }
        else { outbox.append(item) }
        let previous = sendChain
        sendChain = Task { [weak self] in
            await previous?.value
            guard let self, self.outbox.contains(where: { $0.id == item.id }) else { return }
            do {
                try await self.call("postClubMessage", ["text": item.text])
                await self.loadMessages()
                self.outbox.removeAll { $0.id == item.id }
            } catch {
                if let index = self.outbox.firstIndex(where: { $0.id == item.id }) { self.outbox[index].failed = true }
                self.error = error.clubMessage
            }
        }
    }

    func answerRide(_ rideId: String, going: Bool) async {
        guard rideAnswers[rideId] == nil else { return }
        rideAnswers[rideId] = going
        RVHaptic.light()
        do {
            try await call("answerClubRide", ["rideId": rideId, "going": going])
            await loadRides()
        } catch { self.error = error.clubMessage }
        rideAnswers[rideId] = nil
    }

    func loadRides() async {
        do { rides = try await call("listClubRides").featureRows("rides"); clearLoadError() } catch { noteLoadError(error) }
    }

    private func clearLoadError() {
        if let loadError, error == loadError { error = nil }
        loadError = nil
    }

    private func noteLoadError(_ failure: Error) {
        // Seite verlassen: Der abgebrochene Abruf ist kein Fehler.
        guard !Task.isCancelled else { return }
        loadError = failure.clubMessage
        error = loadError
    }
}

struct ClubChatView: View {
    @StateObject private var model: ClubSocialModel
    let myUid: String?
    let isOwner: Bool
    @State private var draft = ""
    @Environment(\.rvTabBarHeight) private var tabBarHeight
    @StateObject private var tabBarHider = TabBarHider()

    init(clubId: String, myUid: String?, isOwner: Bool) {
        _model = StateObject(wrappedValue: ClubSocialModel(clubId: clubId))
        self.myUid = myUid
        self.isOwner = isOwner
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: RVSpacing.s) {
                        if model.messages.isEmpty && model.outbox.isEmpty {
                            Text(featureText("Noch keine Nachrichten. Schreib die erste.", "No messages yet. Write the first one."))
                                .font(.subheadline).foregroundColor(AppColor.textSecondary).padding(RVSpacing.xxl)
                        }
                        ForEach(model.messages, id: \.featureIdentity) { message in bubble(message).id(message.featureString("id")) }
                        ForEach(model.outbox) { item in
                            ChatOutgoingBubble(item: item, retry: { model.enqueue(item) }, discard: { model.outbox.removeAll { $0.id == item.id } })
                                .id(item.id)
                        }
                    }.padding(RVSpacing.l)
                }
                .onChange(of: model.messages.last?.featureString("id")) { id in if let id { proxy.scrollTo(id, anchor: .bottom) } }
                .onChange(of: model.outbox.count) { _ in if let id = model.outbox.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
            if let error = model.error { Text(error).font(.caption).foregroundColor(AppColor.error).padding(.horizontal, RVSpacing.l) }
            HStack(spacing: RVSpacing.s) {
                TextField(featureText("Nachricht an den Club", "Message the club"), text: $draft, axis: .vertical)
                    .lineLimit(1...4).padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                    .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.l))
                RVIconButton(icon: "paperplane.fill", label: featureText("Senden", "Send")) { send() }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(RVSpacing.m)
        }
        .background(AppColor.background.ignoresSafeArea()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Club-Chat", "Club chat")).navigationBarTitleDisplayMode(.inline)
        .task {
            while !Task.isCancelled {
                await model.loadMessages()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        model.enqueue(ChatOutgoing(text: text))
    }

    private func bubble(_ message: [String: Any]) -> some View {
        let mine = message.featureString("authorUid") == myUid
        return HStack {
            if mine { Spacer(minLength: RVSpacing.xxxl) }
            VStack(alignment: .leading, spacing: 2) {
                if !mine { Text(message.featureString("authorName")).font(.caption.weight(.bold)).foregroundColor(AppColor.accent) }
                Text(message.featureString("text")).font(.body)
                Text(Date(timeIntervalSince1970: message.featureNumber("at") / 1000).formatted(date: .omitted, time: .shortened))
                    .font(.caption2).foregroundColor(AppColor.textSecondary)
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .background(mine ? AppColor.accentSoft : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contextMenu {
                if mine || isOwner {
                    Button(role: .destructive) {
                        Task { await model.perform { try await model.call("deleteClubMessage", ["messageId": message.featureString("id")]) }; await model.loadMessages() }
                    } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
                }
                if !mine {
                    Button { Task { await report(message) } } label: { Label(featureText("Melden", "Report"), systemImage: "flag") }
                }
            }
            if !mine { Spacer(minLength: RVSpacing.xxxl) }
        }
    }

    private func report(_ message: [String: Any]) async {
        let sent = await model.perform {
            _ = try await Functions.functions(region: "europe-west3").httpsCallable("submitContentReport").call([
                "targetType": "clubMessage", "targetId": message.featureString("id"), "parentId": model.clubId, "reason": "Club-Nachricht gemeldet"])
        }
        if sent { model.error = featureText("Danke, wir prüfen das.", "Thanks, we will check it.") }
    }
}

struct ClubRidesView: View {
    @StateObject private var model: ClubSocialModel
    let myUid: String?
    let isOwner: Bool
    @State private var creating = false

    init(clubId: String, myUid: String?, isOwner: Bool) {
        _model = StateObject(wrappedValue: ClubSocialModel(clubId: clubId))
        self.myUid = myUid
        self.isOwner = isOwner
    }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.m) {
                Button { creating = true } label: { Label(featureText("Ausfahrt planen", "Plan a ride"), systemImage: "plus") }
                    .buttonStyle(SafetyPrimaryStyle())
                if model.rides.isEmpty {
                    Text(featureText("Noch keine Ausfahrt geplant.", "No ride planned yet.")).font(.subheadline).foregroundColor(AppColor.textSecondary).padding(RVSpacing.xl)
                }
                ForEach(model.rides, id: \.featureIdentity) { ride in card(ride) }
                if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            }.padding(RVSpacing.l)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Ausfahrten", "Rides")).navigationBarTitleDisplayMode(.inline)
        .task { await model.loadRides() }
        .refreshable { await model.loadRides() }
        .sheet(isPresented: $creating, onDismiss: { Task { await model.loadRides() } }) { ClubRideEditor(model: model) }
    }

    private func card(_ ride: [String: Any]) -> some View {
        let rideId = ride.featureString("id")
        let confirmed = ride.featureBool("iAmGoing")
        let going = model.rideAnswers[rideId] ?? confirmed
        let count = max(0, Int(ride.featureNumber("going")) + (going == confirmed ? 0 : (going ? 1 : -1)))
        return FeatureCard(title: ride.featureString("title")) {
            Label(Date(timeIntervalSince1970: ride.featureNumber("startsAt") / 1000).formatted(date: .complete, time: .shortened), systemImage: "calendar").font(.subheadline)
            Label(ride.featureString("place"), systemImage: "mappin.and.ellipse").font(.subheadline)
            if !ride.featureString("note").isEmpty { Text(ride.featureString("note")).font(.footnote).foregroundColor(AppColor.textSecondary) }
            HStack {
                Text(featureText("\(count) dabei", "\(count) going")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                Spacer()
                Button(going ? featureText("Doch nicht", "Cancel") : featureText("Ich komme", "I'm in")) {
                    Task { await model.answerRide(rideId, going: !going) }
                }.font(.subheadline.weight(.bold)).disabled(model.rideAnswers[rideId] != nil)
                if ride.featureString("creatorUid") == myUid || isOwner {
                    Button(role: .destructive) {
                        Task { await model.perform { try await model.call("deleteClubRide", ["rideId": ride.featureString("id")]) }; await model.loadRides() }
                    } label: { Image(systemName: "trash") }.accessibilityLabel(featureText("Ausfahrt löschen", "Delete ride"))
                }
            }
        }
    }
}

private struct ClubRideEditor: View {
    @ObservedObject var model: ClubSocialModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var place = ""
    @State private var note = ""
    @State private var startsAt = Date().addingTimeInterval(86400)
    /// Schon ab dem Tippen gesperrt, weil vor dem Speichern noch die Adresse gesucht wird.
    @State private var saving = false

    private var canCreate: Bool {
        !saving && title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 && place.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(featureText("Titel, z. B. Feierabendrunde", "Title, e.g. evening ride"), text: $title)
                TextField(featureText("Treffpunkt (Adresse oder Ort)", "Meeting point (address or place)"), text: $place)
                DatePicker(featureText("Wann", "When"), selection: $startsAt, in: Date()...)
                TextField(featureText("Hinweis (optional)", "Note (optional)"), text: $note, axis: .vertical).lineLimit(2...4)
                if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            }
            .navigationTitle(featureText("Ausfahrt planen", "Plan a ride")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Anlegen", "Create")) { Task { await create() } }.disabled(!canCreate)
                }
            }
        }
    }

    private func create() async {
        guard canCreate else { return }
        saving = true
        defer { saving = false }
        var data: [String: Any] = ["title": title, "place": place, "note": note, "startsAt": startsAt.timeIntervalSince1970 * 1000]
        // Treffpunkt auf der Karte zeigen, wenn Apple die Adresse findet.
        if let found = try? await CLGeocoder().geocodeAddressString(place).first?.location {
            data["latitude"] = found.coordinate.latitude
            data["longitude"] = found.coordinate.longitude
        }
        if await model.perform({ try await model.call("createClubRide", data) }) { dismiss() }
    }
}

/// Einladen per QR-Code oder Link: Die Person öffnet damit die Clubseite und tippt auf Beitreten.
struct ClubInviteView: View {
    let clubId: String
    let name: String
    private var link: String { "https://cellystudio.de/rideverse/share/club/" + clubId }

    var body: some View {
        VStack(spacing: RVSpacing.l) {
            Text(featureText("Mit der iPhone-Kamera scannen und in RideVerse beitreten.", "Scan with the iPhone camera and join in RideVerse."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            if let image = QRCode.image(link) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 240, height: 240)
                    .padding(RVSpacing.l).background(Color.white, in: RoundedRectangle(cornerRadius: RVRadius.m))
                if let url = URL(string: link) {
                    ShareLink(item: url, message: Text(name)) { Label(featureText("Club-Link teilen", "Share club link"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(SafetyPrimaryStyle())
                }
            }
            Spacer()
        }
        .padding(RVSpacing.xl)
        .background(AppColor.background.ignoresSafeArea()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Einladen", "Invite")).navigationBarTitleDisplayMode(.inline)
    }
}

/// `rideverse://club?id=…` öffnet die Clubseite.
@MainActor final class ClubLinkRouter: ObservableObject {
    static let shared = ClubLinkRouter()
    @Published var clubId: String?
}

/// Die drei Einstiege auf der Clubseite (nur für Mitglieder) als große Kacheln.
struct ClubSocialLinks: View {
    let clubId: String
    let name: String
    let myUid: String?
    let isOwner: Bool

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            NavigationLink { ClubChatView(clubId: clubId, myUid: myUid, isOwner: isOwner) } label: {
                tile("bubble.left.and.bubble.right.fill", featureText("Chat", "Chat"))
            }.buttonStyle(RVPressStyle())
            NavigationLink { ClubRidesView(clubId: clubId, myUid: myUid, isOwner: isOwner) } label: {
                tile("flag.checkered", featureText("Ausfahrten", "Rides"))
            }.buttonStyle(RVPressStyle())
            NavigationLink { ClubInviteView(clubId: clubId, name: name) } label: {
                tile("qrcode", featureText("Einladen", "Invite"))
            }.buttonStyle(RVPressStyle())
        }
    }

    private func tile(_ icon: String, _ title: String) -> some View {
        VStack(spacing: RVSpacing.s) {
            RVIconTile(icon: icon, size: 44)
            Text(title).font(.footnote.weight(.bold)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .contentShape(Rectangle())
    }
}
