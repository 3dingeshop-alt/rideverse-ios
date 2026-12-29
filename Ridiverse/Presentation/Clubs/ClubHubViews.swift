import SwiftUI
import FirebaseFunctions

struct ClubNotice {
    let text: String
    let authorUid: String
    let at: Double
}

struct ClubPoll: Identifiable {
    let id: String
    let question: String
    let options: [String]
    var counts: [Int]
    var myVote: Int
    let creatorUid: String
    let creatorName: String

    init(_ row: [String: Any]) {
        id = row.featureString("id")
        question = row.featureString("question")
        options = row["options"] as? [String] ?? []
        counts = (row["counts"] as? [NSNumber])?.map { $0.intValue } ?? []
        myVote = (row["myVote"] as? NSNumber)?.intValue ?? -1
        creatorUid = row.featureString("creatorUid")
        creatorName = row.featureString("creatorName")
    }
}

/// Ankündigung und Abstimmungen (Server: `clubs-hub.js`). Antwortet der Server nicht (noch nicht ausgerollt), bleibt
/// `available` falsch und auf der Clubseite erscheint davon nichts.
@MainActor final class ClubHubModel: ObservableObject {
    @Published private(set) var available = false
    @Published private(set) var notice: ClubNotice?
    @Published private(set) var polls: [ClubPoll] = []
    @Published var message: String?
    @Published private(set) var busy = false
    @Published private(set) var loadFailed = false
    private var voting: Set<String> = []
    let clubId: String
    private let functions = Functions.functions(region: "europe-west3")

    init(clubId: String) { self.clubId = clubId }

    @discardableResult private func call(_ name: String, _ values: [String: Any] = [:]) async throws -> [String: Any] {
        var data = values
        data["clubId"] = clubId
        return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func load() async {
        let result: [String: Any]
        do { result = try await call("getClubHub") } catch {
            // Gibt es die Funktion auf dem Server (noch) nicht, bleibt der Bereich weg. Alles andere ist eine Störung.
            let failure = error as NSError
            let missing = [FunctionsErrorCode.notFound.rawValue, FunctionsErrorCode.unimplemented.rawValue, FunctionsErrorCode.permissionDenied.rawValue]
            let cancelled = Task.isCancelled || failure.code == FunctionsErrorCode.cancelled.rawValue
            loadFailed = !cancelled && !(failure.domain == FunctionsErrorDomain && missing.contains(failure.code))
            return
        }
        loadFailed = false
        let record = result.featureRecord("notice")
        notice = record.isEmpty ? nil : ClubNotice(text: record.featureString("text"), authorUid: record.featureString("authorUid"), at: record.featureNumber("at"))
        polls = result.featureRows("polls").map { ClubPoll($0) }
        available = true
    }

    private func perform(_ action: () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await action()
            message = nil
            await load()
            return true
        } catch {
            message = error.clubMessage
            return false
        }
    }

    func saveNotice(_ text: String) async -> Bool { await perform { try await self.call("setClubNotice", ["text": text]) } }
    func createPoll(_ question: String, _ options: [String]) async -> Bool { await perform { try await self.call("createClubPoll", ["question": question, "options": options]) } }
    func deletePoll(_ pollId: String) async { _ = await perform { try await self.call("deleteClubPoll", ["pollId": pollId]) } }

    /// Stimme sofort anzeigen; bei einem Fehler den Serverstand zurückholen.
    func vote(_ pollId: String, _ option: Int) async {
        guard !voting.contains(pollId), let index = polls.firstIndex(where: { $0.id == pollId }) else { return }
        var poll = polls[index]
        guard poll.myVote != option, poll.counts.indices.contains(option) else { return }
        if poll.counts.indices.contains(poll.myVote) { poll.counts[poll.myVote] = max(0, poll.counts[poll.myVote] - 1) }
        poll.counts[option] += 1
        poll.myVote = option
        polls[index] = poll
        voting.insert(pollId)
        RVHaptic.light()
        do {
            try await call("voteClubPoll", ["pollId": pollId, "option": option])
            message = nil
        } catch {
            message = error.clubMessage
            await load()
        }
        voting.remove(pollId)
    }

    func report(_ type: String, _ id: String) async {
        do {
            _ = try await functions.httpsCallable("submitContentReport").call(["targetType": type, "targetId": id, "parentId": clubId, "reason": "Club-Inhalt gemeldet"])
            message = featureText("Danke, wir prüfen das.", "Thanks, we will check it.")
        } catch { message = error.clubMessage }
    }
}

/// Bereich für Mitglieder: nächste Ausfahrt, Einstiege, Ankündigung und Abstimmungen.
struct ClubMemberArea: View {
    let clubId: String
    let name: String
    let myUid: String?
    let isOwner: Bool
    @StateObject private var hub: ClubHubModel
    @StateObject private var social: ClubSocialModel
    @State private var editingNotice = false
    @State private var creatingPoll = false

    init(clubId: String, name: String, myUid: String?, isOwner: Bool) {
        self.clubId = clubId
        self.name = name
        self.myUid = myUid
        self.isOwner = isOwner
        _hub = StateObject(wrappedValue: ClubHubModel(clubId: clubId))
        _social = StateObject(wrappedValue: ClubSocialModel(clubId: clubId))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            if let notice = hub.notice { noticeCard(notice) }
            if hub.loadFailed {
                HStack(spacing: RVSpacing.s) {
                    Text(featureText("Ankündigung und Abstimmungen konnten nicht geladen werden.", "Announcement and polls could not be loaded.")).font(.footnote).foregroundColor(AppColor.warning)
                    Spacer(minLength: 0)
                    Button(featureText("Erneut", "Retry")) { Task { await hub.load() } }.font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
                }
            }
            if let ride = social.rides.first { nextRide(ride) }
            ClubSocialLinks(clubId: clubId, name: name, myUid: myUid, isOwner: isOwner)
            if hub.available {
                HStack(spacing: RVSpacing.s) {
                    smallButton(featureText("Abstimmung", "Poll"), icon: "chart.bar.fill") { creatingPoll = true }
                    if isOwner {
                        smallButton(featureText("Ankündigung", "Announcement"), icon: "megaphone.fill") { editingNotice = true }
                    }
                }
                ForEach(hub.polls) { poll in pollCard(poll) }
            }
            if let message = hub.message { Text(message).font(.footnote).foregroundColor(AppColor.accent) }
        }
        .task { await hub.load(); await social.loadRides() }
        .sheet(isPresented: $editingNotice) { ClubNoticeEditor(hub: hub, text: hub.notice?.text ?? "") }
        .sheet(isPresented: $creatingPoll) { ClubPollEditor(hub: hub) }
    }

    private func noticeCard(_ notice: ClubNotice) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            RVIconTile(icon: "megaphone.fill", tint: AppColor.gold, size: 36)
            Text(notice.text).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if notice.authorUid != myUid {
                Menu {
                    Button { Task { await hub.report("clubNotice", "notice") } } label: { Label(featureText("Melden", "Report"), systemImage: "flag") }
                } label: { Image(systemName: "ellipsis").foregroundColor(AppColor.textSecondary).frame(width: 28, height: 28).contentShape(Rectangle()) }
            }
        }
        .padding(RVSpacing.m)
        .background(AppColor.gold.opacity(0.14), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func nextRide(_ ride: [String: Any]) -> some View {
        let rideId = ride.featureString("id")
        let confirmed = ride.featureBool("iAmGoing")
        let going = social.rideAnswers[rideId] ?? confirmed
        let count = max(0, Int(ride.featureNumber("going")) + (going == confirmed ? 0 : (going ? 1 : -1)))
        let start = Date(timeIntervalSince1970: ride.featureNumber("startsAt") / 1000)
        return HStack(spacing: RVSpacing.m) {
            VStack(spacing: 0) {
                Text(start.formatted(.dateTime.day())).font(.title2.weight(.heavy))
                Text(start.formatted(.dateTime.month(.abbreviated))).font(.caption.weight(.heavy))
            }
            .foregroundColor(AppColor.onBrand)
            .frame(width: 58, height: 62)
            .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(featureText("NÄCHSTE AUSFAHRT", "NEXT RIDE")).font(.caption2.weight(.heavy)).foregroundColor(AppColor.accent)
                Text(ride.featureString("title")).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(start.formatted(date: .omitted, time: .shortened) + " · " + ride.featureString("place"))
                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                Text(featureText("\(count) dabei", "\(count) going")).font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            Button { Task { await social.answerRide(rideId, going: !going) } } label: {
                Image(systemName: going ? "checkmark.circle.fill" : "plus.circle")
                    .font(.largeTitle)
                    .foregroundColor(going ? AppColor.success : AppColor.accent)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(RVPressStyle(scale: 0.9))
            .disabled(social.rideAnswers[rideId] != nil)
            .accessibilityLabel(going ? featureText("Doch nicht", "Cancel") : featureText("Ich komme", "I'm in"))
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func smallButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle())
    }

    private func pollCard(_ poll: ClubPoll) -> some View {
        let total = poll.counts.reduce(0, +)
        return VStack(alignment: .leading, spacing: RVSpacing.s) {
            HStack(alignment: .top) {
                Text(poll.question).font(.headline).foregroundColor(AppColor.textPrimary)
                Spacer(minLength: 0)
                Menu {
                    if poll.creatorUid == myUid || isOwner {
                        Button(role: .destructive) { Task { await hub.deletePoll(poll.id) } } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
                    }
                    if poll.creatorUid != myUid {
                        Button { Task { await hub.report("clubPoll", poll.id) } } label: { Label(featureText("Melden", "Report"), systemImage: "flag") }
                    }
                } label: { Image(systemName: "ellipsis").foregroundColor(AppColor.textSecondary).frame(width: 28, height: 28).contentShape(Rectangle()) }
            }
            ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                pollOption(poll, index: index, option: option, total: total)
            }
            Text(featureText("\(total) Stimmen · von \(poll.creatorName)", "\(total) votes · by \(poll.creatorName)"))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
        .padding(RVSpacing.m)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func pollOption(_ poll: ClubPoll, index: Int, option: String, total: Int) -> some View {
        let count = poll.counts.indices.contains(index) ? poll.counts[index] : 0
        let share: CGFloat = total > 0 ? CGFloat(count) / CGFloat(total) : 0
        let mine = poll.myVote == index
        return Button { Task { await hub.vote(poll.id, index) } } label: {
            HStack(spacing: RVSpacing.s) {
                Image(systemName: mine ? "checkmark.circle.fill" : "circle").foregroundColor(mine ? AppColor.accent : AppColor.textSecondary)
                Text(option).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(count)").font(.subheadline.weight(.heavy)).foregroundColor(AppColor.textSecondary)
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, 12)
            .background(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().fill(mine ? AppColor.accentSoft : AppColor.textSecondary.opacity(0.14)).frame(width: geo.size.width * share)
                }
            }
            .background(AppColor.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
    }
}

private struct ClubNoticeEditor: View {
    @ObservedObject var hub: ClubHubModel
    @State var text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField(featureText("Was sollen alle wissen?", "What should everyone know?"), text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .onChange(of: text) { value in if value.count > 300 { text = String(value.prefix(300)) } }
                Text(featureText("Steht oben auf der Clubseite. Leer speichern entfernt sie.", "Shown at the top of the club page. Save empty to remove it."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if let message = hub.message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
            }
            .navigationTitle(featureText("Ankündigung", "Announcement")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Speichern", "Save")) { Task { if await hub.saveNotice(text) { dismiss() } } }.disabled(hub.busy)
                }
            }
        }
    }
}

private struct ClubPollEditor: View {
    @ObservedObject var hub: ClubHubModel
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var first = ""
    @State private var second = ""
    @State private var third = ""
    @State private var fourth = ""

    private var options: [String] {
        let all: [String] = [first, second, third, fourth]
        return all.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(featureText("Schnellstart", "Quick start")) {
                    template(featureText("Wann fahren wir?", "When do we ride?"), featureText("Samstag", "Saturday"), featureText("Sonntag", "Sunday"))
                    template(featureText("Wohin geht's?", "Where to?"), featureText("Zum See", "To the lake"), featureText("In die Berge", "To the hills"))
                    template(featureText("Schrauberabend diese Woche?", "Wrench night this week?"), featureText("Bin dabei", "I'm in"), featureText("Geht nicht", "Can't"))
                }
                Section {
                    TextField(featureText("Frage", "Question"), text: $question)
                    TextField(featureText("Antwort 1", "Answer 1"), text: $first)
                    TextField(featureText("Antwort 2", "Answer 2"), text: $second)
                    TextField(featureText("Antwort 3 (optional)", "Answer 3 (optional)"), text: $third)
                    TextField(featureText("Antwort 4 (optional)", "Answer 4 (optional)"), text: $fourth)
                }
                if let message = hub.message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
            }
            .navigationTitle(featureText("Abstimmung", "Poll")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Starten", "Start")) { Task { if await hub.createPoll(question, options) { dismiss() } } }
                        .disabled(hub.busy || question.trimmingCharacters(in: .whitespaces).count < 3 || Set(options).count < 2)
                }
            }
        }
    }

    private func template(_ title: String, _ a: String, _ b: String) -> some View {
        Button(title) { question = title; first = a; second = b; third = ""; fourth = "" }
    }
}
