import SwiftUI
import FirebaseFunctions
import AVKit

struct SystemAccountIdentity: View {
    let user: User
    let own: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.l) {
            AuthorAvatar(avatarUrl:user.avatarUrl,username:user.username,size:80)
            Text(user.displayName.isEmpty ? user.username : user.displayName).font(.largeTitle.bold())
            Text("@"+user.username).foregroundColor(AppColor.textSecondary)
            SystemAccountNotice()
            Text(featureText("Offizielle Hinweise zur Moderation. Antworten, Folgen und Freundschaftsanfragen sind hier nicht möglich.","Official moderation notices. Replies, follows and friend requests are unavailable.")).foregroundColor(AppColor.textSecondary)
            if own {NavigationLink {SystemConsoleView()} label:{Label(featureText("KI-Verwaltung öffnen","Open AI administration"),systemImage:"checkmark.shield")}}
        }.padding(RVSpacing.l).frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct SystemAccountNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Label(featureText("KI-Systemkonto", "AI system account"), systemImage: "sparkles").font(.headline)
            Text(featureText("Dieser Assistent prüft Inhalte vor. Entscheidungen über Sperren und Löschungen treffen Menschen. KI kann Fehler machen.", "This assistant reviews content. People decide suspensions and deletions. AI can make mistakes."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
        }.padding(RVSpacing.m).frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct SystemAccountProfile: View {
    let uid: String
    let own: Bool
    @State private var official = false
    @State private var reviewPending = false
    var body: some View {
        Group {
            if reviewPending {
                Label(featureText("Prüfung offen · kein bestätigter Verstoß", "Review pending · no confirmed violation"),systemImage:"info.circle")
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.m)
            }
            if official {
                SystemAccountNotice()
                Text(featureText("Freigeben veröffentlicht den Inhalt. Zurückhalten lässt ihn unsichtbar und offen. Kein Verstoß schließt nur den Fall.", "Release publishes the content. Hold keeps it hidden and open. No violation only closes the case."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if own { NavigationLink { SystemConsoleView() } label: {
                    Label(featureText("KI-Verwaltung öffnen", "Open AI administration"), systemImage: "checkmark.shield").padding()
                } }
            }
        }.task(id: uid) {
            let response = try? await Functions.functions(region: "europe-west3").httpsCallable("getModerationAssistantProfile").call(["targetUid":uid])
            official = (response?.data as? [String:Any])?["systemAccount"] as? Bool ?? false
            reviewPending = (response?.data as? [String:Any])?["reviewPending"] as? Bool ?? false
        }
    }
}
struct SystemConsoleView: View {
    @State private var counts: [String:Int] = [:]
    @State private var message = ""
    var body: some View {
        List {
            SystemAccountNotice()
            ForEach(["QUEUED", "PROCESSING", "REVIEW"], id: \.self) { status in HStack { Text(status); Spacer(); Text("\(counts[status] ?? 0)") } }
            Text(featureText("Freigaben und Sperren bearbeitest du mit deinem Admin-Konto.", "Use your admin account for approvals and suspensions."))
            if !message.isEmpty { Text(message) }
        }.navigationTitle(featureText("KI-Arbeitsstatus", "AI work status")).task {
            do { let response = try await Functions.functions(region:"europe-west3").httpsCallable("getSystemConsoleStatus").call(); counts = (response.data as? [String:Any])?["counts"] as? [String:Int] ?? [:] }
            catch { message = error.localizedDescription }
        }
    }
}
@MainActor final class ModerationAssistantModel: ObservableObject {
    @Published var items: [[String: Any]] = []
    @Published var busy = false
    @Published var error: String?
    func load() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            let response = try await Functions.functions(region: "europe-west3").httpsCallable("listModerationAssistant").call()
            items = (response.data as? [String:Any])?["items"] as? [[String:Any]] ?? []
        } catch { self.error = error.localizedDescription }
    }
    func decide(id: String, decision: String, correct: Bool, note: String) async {
        guard !busy else { return }; busy = true
        do {
            _ = try await Functions.functions(region: "europe-west3").httpsCallable("reviewModerationAssistant").call(["id": id, "decision": decision, "correct": correct, "note": note])
            items.removeAll { $0["id"] as? String == id }
        } catch { self.error = error.localizedDescription }
        busy = false
    }
}
struct ModerationAssistantView: View {
    @StateObject private var model = ModerationAssistantModel()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                SystemAccountNotice()
                if model.busy { ProgressView() }
                if let error = model.error { Text(error).foregroundColor(AppColor.error) }
                if model.items.isEmpty && !model.busy { Text(featureText("Keine offenen Prüfungen.", "No pending reviews.")) }
                ForEach(model.items.indices, id: \.self) { index in ModerationCaseView(row: model.items[index], model: model) }
            }.padding(RVSpacing.m)
        }.background(RVBackdrop()).navigationTitle(featureText("KI-Vorprüfung", "AI review"))
        .task { await model.load() }.refreshable { await model.load() }
    }
}
private struct ModerationCaseView: View {
    let row: [String:Any]
    @ObservedObject var model: ModerationAssistantModel
    @State private var correct = true
    @State private var note = ""
    @State private var player: AVPlayer?
    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(row["title"] as? String ?? "").font(.headline)
            Text(row["status"] as? String ?? "").font(.caption).foregroundColor(AppColor.textSecondary)
            if let preview = row["previewUrl"] as? String, let url = URL(string: preview) {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }.frame(maxHeight: 200)
            }
            if let playback = row["playbackUrl"] as? String, let url = URL(string:playback) {
                if let player { VideoPlayer(player:player).frame(height:220).onDisappear { player.pause() } }
                else { Button(featureText("Video prüfen", "Review video")) { player = AVPlayer(url:url); player?.play() } }
            }
            if let uid = row["ownerUid"] as? String, !uid.isEmpty { NavigationLink(featureText("Profil ansehen", "View profile")) { UserProfileView(uid: uid) } }
            if let assessment = row["assessment"] as? [String:Any] { Text(assessment["reason"] as? String ?? "") }
            if let recommendation=row["reviewerRecommendation"] as? String {
                Text(featureText("Prüfer-Empfehlung: ", "Reviewer recommendation: ") + (recommendation=="APPROVE" ? featureText("freigeben","release"):featureText("ablehnen","reject"))).foregroundColor(AppColor.accent)
            }
            Toggle(featureText("KI-Einschätzung war zutreffend", "AI assessment was correct"), isOn: $correct)
            TextField(featureText("Deine Korrektur / Begründung", "Your correction / reason"), text: $note, axis: .vertical)
            if ["REVIEW","QUEUED","HELD"].contains(row["status"] as? String ?? "") {
                if row["canFinalDecide"] as? Bool == true {
                    VStack(alignment:.leading) {
                        Button(featureText("Inhalt freigeben", "Release content")) { decide("approve") }
                        Button(featureText("Unsichtbar zurückhalten", "Keep hidden")) { decide("hold") }
                        Button(featureText("Kein Verstoß · Fall schließen", "No violation · Close case")) { decide("dismiss") }
                        if ["upload", "content"].contains(row["kind"] as? String ?? "") {
                            Button(featureText("Löschen", "Delete"), role: .destructive) { decide("delete") }
                        }
                    }.disabled(model.busy)
                } else {
                    HStack {
                        Button(featureText("Freigabe empfehlen", "Recommend release")) { decide("recommendApprove") }
                        Button(featureText("Ablehnung empfehlen", "Recommend rejection")) { decide("recommendReject") }
                    }.disabled(model.busy)
                }
            }
        }.padding(RVSpacing.m).background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.m))
    }
    private func decide(_ value: String) { Task { await model.decide(id: row["id"] as? String ?? "", decision: value, correct: correct, note: note) } }
}
