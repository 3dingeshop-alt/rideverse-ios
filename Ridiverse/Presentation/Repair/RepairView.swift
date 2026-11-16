import SwiftUI
import FirebaseFirestore
import FirebaseFunctions

@MainActor
final class RepairViewModel: ObservableObject {
    @Published var entries: [RepairEntry] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var query = ""
    @Published var vehicleFilter: VehicleCategory?

    // Fehlercode-Suche
    @Published var lookupCategory: VehicleCategory = .eScooter
    @Published var lookupBrand = ""
    @Published var lookupModel = ""
    @Published var lookupCode = ""
    // Problem beschreiben: kurze Grundantwort der KI, auch kostenlos (Tageslimit und Zwischenspeicher liegen auf dem Server).
    @Published var problemText = ""
    @Published var hintText: String?
    @Published var hintError: String?
    @Published var hintLoading = false
    func askProblemHint() async {
        let text = problemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 8, !hintLoading else { return }
        hintLoading = true; hintError = nil; hintText = nil
        defer { hintLoading = false }
        do {
            let lang = Locale.current.language.languageCode?.identifier == "de" ? "de" : "en"
            hintText = try await AiRepository.shared.problemHint(category: lookupCategory.rawValue, brand: lookupBrand.trimmingCharacters(in: .whitespacesAndNewlines), model: lookupModel.trimmingCharacters(in: .whitespacesAndNewlines), text: text, lang: lang)
        } catch { hintError = error.aiMessage }
    }
    @Published var isLookingUp = false
    @Published var lookupResult: RepairEntry?
    @Published var lookupError: String?
    @Published var lookupStatus: String?

    struct RecentLookup:Codable,Identifiable {
        let category:String,brand:String,model:String,code:String
        var id:String {[category,brand,model,code].joined(separator:"|").lowercased()}
    }
    @Published var recent:[RecentLookup]=[]
    private var historyOwner:String?
    private func rememberLookup() {
        guard let uid=historyOwner else{return}
        let item=RecentLookup(category:lookupCategory.rawValue,brand:lookupBrand.trimmingCharacters(in:.whitespacesAndNewlines),model:lookupModel.trimmingCharacters(in:.whitespacesAndNewlines),code:lookupCode.trimmingCharacters(in:.whitespacesAndNewlines))
        recent=Array(([item]+recent.filter {$0.id != item.id}).prefix(10))
        if let data=try? JSONEncoder().encode(recent) {UserDefaults.standard.set(data,forKey:"repair-history-"+uid)}
    }
    func repeatLookup(_ item:RecentLookup) async {lookupCategory=VehicleCategory(rawValue:item.category) ?? .eScooter;lookupBrand=item.brand;lookupModel=item.model;lookupCode=item.code;await lookup()}
    func clearRecent() {if let uid=historyOwner {UserDefaults.standard.removeObject(forKey:"repair-history-"+uid)};recent=[]}
    var matchingRecent:[RecentLookup] {recent.filter {$0.category==lookupCategory.rawValue && (lookupBrand.isEmpty || $0.brand.caseInsensitiveCompare(lookupBrand) == .orderedSame) && (lookupModel.isEmpty || $0.model.caseInsensitiveCompare(lookupModel) == .orderedSame)}}
    private let repo = RepairRepository()
    private let garage = GarageRepository()
    private var lookupListener: ListenerRegistration?
    private var handledLookupRequests = Set<String>()
    private var lookupGeneration = 0

    func prefill(user: User) async {
        historyOwner=user.uid
        recent=UserDefaults.standard.data(forKey:"repair-history-"+user.uid).flatMap {try? JSONDecoder().decode([RecentLookup].self,from:$0)} ?? []
        let vehicles = (try? await garage.getScooters(ownerUid: user.uid)) ?? []
        if let selected = vehicles.first(where: { $0.isSelected }) ?? vehicles.first {
            if lookupBrand != selected.brand || lookupModel != selected.model || lookupCategory != selected.vehicleCategory {
                lookupGeneration += 1; lookupListener?.remove(); lookupListener = nil
                lookupCode = ""; lookupResult = nil; lookupStatus = nil; isLookingUp = false
            }
            lookupCategory = selected.vehicleCategory
            lookupBrand = selected.brand
            lookupModel = selected.model
            vehicleFilter = selected.vehicleCategory
        } else {
            lookupGeneration += 1; lookupListener?.remove(); lookupListener = nil
            lookupBrand = ""; lookupModel = ""; lookupResult = nil; lookupStatus = nil; isLookingUp = false
            if let first = user.vehicleCategories.first { lookupCategory = first; vehicleFilter = first }
        }
    }

    func search() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            entries = try await repo.search(query: query, vehicleCategory: vehicleFilter)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func lookup() async {
        let brand = lookupBrand.trimmingCharacters(in: .whitespaces)
        let model = lookupModel.trimmingCharacters(in: .whitespaces)
        let code = lookupCode.trimmingCharacters(in: .whitespaces)
        guard !brand.isEmpty, !model.isEmpty, !code.isEmpty else { return }
        rememberLookup()
        lookupGeneration += 1
        let generation = lookupGeneration
        isLookingUp = true
        lookupError = nil
        lookupResult = nil
        lookupStatus = nil
        lookupListener?.remove()
        lookupListener = nil
        do {
            let entry = try await repo.lookupErrorCode(vehicleCategory: lookupCategory, brand: brand, model: model, errorCode: code)
            guard generation == lookupGeneration else { return }
            guard entry.lookupPending, let requestId = entry.lookupRequestId else {
                lookupResult = entry
                isLookingUp = false
                return
            }
            lookupStatus = NSLocalizedString("Deine Suche ist vorgemerkt. Unser Recherche-Assistent prüft den Fehlercode anhand verlässlicher Quellen. Das kann ein paar Minuten dauern. Sobald ein geprüfter Treffer bereitsteht, findest du ihn hier.", comment: "")
            lookupListener = repo.observeLookupRequest(id: requestId) { [weak self] data in
                Task { @MainActor in
                    guard let self, self.lookupGeneration == generation else { return }
                    let status = data.string("status")
                    if status == "complete" {
                        guard !self.handledLookupRequests.contains(requestId) else { return }
                        self.handledLookupRequests.insert(requestId)
                        self.lookupListener?.remove()
                        self.lookupListener = nil
                        let entryId = data.string("resultEntryId")
                        Task {
                            do {
                                guard let result = try await self.repo.getRepairEntry(id: entryId), !result.title.isEmpty else {
                                    throw RepairRepositoryError.invalidResponse
                                }
                                guard self.lookupGeneration == generation else { return }
                                self.lookupResult = result
                                if !self.entries.contains(where: { $0.id == result.id }) {
                                    self.entries.insert(result, at: 0)
                                }
                                self.lookupStatus = nil
                            } catch {
                                guard self.lookupGeneration == generation else { return }
                                self.lookupError = error.localizedDescription
                                self.lookupStatus = nil
                            }
                            self.isLookingUp = false
                        }
                    } else if status == "not_found" || status == "failed" {
                        self.lookupListener?.remove()
                        self.lookupListener = nil
                        self.isLookingUp = false
                        self.lookupStatus = nil
                        self.lookupError = status == "not_found"
                            ? NSLocalizedString("Die KI hat keinen ausreichend belegten Treffer gefunden und nichts gespeichert.", comment: "")
                            : (data.string("lastError").isEmpty ? NSLocalizedString("Die Recherche ist fehlgeschlagen. Bitte später erneut versuchen.", comment: "") : data.string("lastError"))
                    }
                }
            }
        } catch {
            guard lookupGeneration == generation else { return }
            lookupError = error.localizedDescription
            isLookingUp = false
        }
    }
}

struct RepairView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = RepairViewModel()
    @State private var mode: Mode = .lookup
    @State private var showAssistant = false
    @State private var showPlus = false

    enum Mode: String, CaseIterable, Identifiable {
        case lookup = "Fehlercode"
        case database = "Datenbank"
        case assistant = "KI-Chat"
        var id: String { rawValue }
        var symbol: String { switch self { case .lookup: return "number.square"; case .database: return "books.vertical"; case .assistant: return "sparkles" } }
        var english: String { switch self { case .lookup: return "Error code"; case .database: return "Database"; case .assistant: return "AI chat" } }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reparatur")
                        .font(.largeTitle.bold())
                        .foregroundColor(AppColor.textPrimary)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                    // Kompakte Auswahl statt großer Kacheln: Symbol und Beschriftung nebeneinander, 40 pt hoch.
                    HStack(spacing:RVSpacing.s) {
                        ForEach(Mode.allCases) { option in
                            Button { if option == .assistant { if auth.currentUser?.isPlus == true { showAssistant = true } else { showPlus = true } } else { mode = option } } label: {
                                HStack(spacing:6) {
                                    Image(systemName:option.symbol).font(.subheadline)
                                    Text(featureText(option.rawValue,option.english)).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                }.frame(maxWidth:.infinity,minHeight:40)
                                .foregroundColor(mode == option ? AppColor.onBrand : AppColor.textPrimary)
                                .background(mode == option ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceElevated),in:Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,20)
                    do {
                        Text(featureText("KI kann Fehler machen.","AI can make mistakes.")).font(.subheadline.bold()).foregroundColor(AppColor.accent).padding(.horizontal,20)
                    }
                    switch mode {
                    case .lookup: lookupSection
                    case .database: databaseSection
                    case .assistant: EmptyView() // öffnet den KI-Chat als eigene Seite
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showAssistant) { AiChatView() }
            .sheet(isPresented: $showPlus) { if let user = auth.currentUser { NavigationStack { PlusStatusView(user: user) } } }
        }
        .task {
            if let user = auth.currentUser { await vm.prefill(user: user) }
            await vm.search()
        }
    }

    // MARK: - Fehlercode nachschlagen

    private var lookupSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if vm.isLookingUp, let status = vm.lookupStatus {
                    HStack(alignment: .top, spacing: 10) {
                        ProgressView().tint(AppColor.accent)
                        Text(status).font(.footnote).foregroundColor(AppColor.accent)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColor.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                }
                Text("Fahrzeugtyp").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                VehicleCategorySingleSelectRow(selected: $vm.lookupCategory)
                RidiverseTextField(label: "Marke", text: $vm.lookupBrand, capitalization: .words)
                RidiverseTextField(label: "Modell", text: $vm.lookupModel, capitalization: .words)
                RidiverseTextField(label: "Fehlercode (z.B. E02)", text: $vm.lookupCode, capitalization: .characters)
                RidiversePrimaryButton(
                    title: "Nachschlagen",
                    isLoading: vm.isLookingUp,
                    isEnabled: !vm.lookupBrand.isEmpty && !vm.lookupModel.isEmpty && !vm.lookupCode.isEmpty
                ) {
                    Task { await vm.lookup() }
                }
                if let error = vm.lookupError {
                    Text(error).font(.footnote).foregroundColor(AppColor.error)
                }
                if let result = vm.lookupResult {
                    RepairEntryCard(entry: result, expanded: true)
                }
                problemHintCard
                recentLookups
            }
            .padding(20)
        }
    }

    private var recentLookups:some View {
        FeatureCard(title:featureText("Zuletzt nachgeschlagen","Recent lookups")) {
            if vm.matchingRecent.isEmpty {Text(featureText("Deine letzten Fehlercodes für dieses Fahrzeug erscheinen hier.","Your recent error codes for this vehicle appear here.")).font(.footnote).foregroundColor(AppColor.textSecondary)}
            ForEach(vm.matchingRecent) {item in
                Button {Task {await vm.repeatLookup(item)}} label:{HStack {VStack(alignment:.leading) {Text(item.code).font(.headline);Text(item.brand+" "+item.model).font(.caption)};Spacer();Image(systemName:"arrow.up.right")}.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,5)}.disabled(vm.isLookingUp)
            }
            if !vm.recent.isEmpty {Button(featureText("Verlauf löschen","Clear history")){vm.clearRecent()}.font(.caption)}
        }
    }
    /// „Problem beschreiben“: kurze Grundantwort der KI für alle; ausführlicher Chat und Bilddiagnose gibt es mit Plus.
    private var problemHintCard: some View {
        FeatureCard(title: featureText("Kein Fehlercode? Problem beschreiben", "No error code? Describe the problem")) {
            RidiverseTextField(label: LocalizedStringKey(featureText("Was passiert?", "What is happening?")), text: $vm.problemText)
                .onChange(of: vm.problemText) { value in if value.count > 500 { vm.problemText = String(value.prefix(500)) } }
            Button(featureText("Hinweis anzeigen", "Show hint")) { Task { await vm.askProblemHint() } }
                .buttonStyle(SafetyPrimaryStyle())
                .disabled(vm.hintLoading || vm.problemText.trimmingCharacters(in: .whitespacesAndNewlines).count < 8)
            if vm.hintLoading { ProgressView().tint(AppColor.accent) }
            if let error = vm.hintError { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            if let hint = vm.hintText {
                Text(hint).font(.subheadline).foregroundColor(AppColor.textPrimary)
                Text(featureText("Grundlegende Einschätzung der KI. Sie kann sich irren und ersetzt keine Werkstatt. Ausführlicher geht es mit dem KI-Chat (Plus).", "Basic AI assessment. It can be wrong and does not replace a workshop. For more detail use the AI chat (Plus).")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
    }

    // MARK: - Datenbank

    private var databaseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            RidiverseTextField(label: "Fehlercode, Marke oder Modell suchen", text: $vm.query)
                .padding(.horizontal, 20)
                .onChange(of: vm.query) { _ in Task { await vm.search() } }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    RidiverseChip(title: VehicleCategory.allVehiclesLabel, isSelected: vm.vehicleFilter == nil, onDark: false) {
                        vm.vehicleFilter = nil
                        Task { await vm.search() }
                    }
                    ForEach(VehicleCategory.allCases) { category in
                    RidiverseChip(title: category.localizedLabel, isSelected: vm.vehicleFilter == category, onDark: false) {
                            vm.vehicleFilter = category
                            Task { await vm.search() }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }

            if vm.isLoading && vm.entries.isEmpty {
                ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = vm.loadError, vm.entries.isEmpty {
                ErrorStateView(message: error) { Task { await vm.search() } }
            } else if vm.entries.isEmpty {
                EmptyStateView(message: NSLocalizedString("Keine Einträge gefunden. Nutze den Reiter „Fehlercode“, um einen neuen Code nachzuschlagen.", comment: ""), systemImage: "wrench")
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(vm.entries) { entry in
                            RepairEntryCard(entry: entry, expanded: false)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

struct RepairEntryCard: View {
    let entry: RepairEntry
    @State var expanded: Bool

    init(entry: RepairEntry, expanded: Bool) {
        self.entry = entry
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation { expanded.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(entry.errorCode) · \(entry.vehicleCategory.localizedLabel) \(entry.brand) \(entry.model)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColor.accent)
                            .lineLimit(1)
                        Text(entry.title)
                            .font(.headline)
                            .foregroundColor(AppColor.textPrimary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(AppColor.textSecondary)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                RidiverseChip(title: NSLocalizedString(entry.difficulty.germanLabel, comment: ""), onDark: false)
                if entry.communityVerified {
                    RidiverseChip(title: NSLocalizedString("Community-geprüft", comment: ""), isSelected: true)
                } else {
                    RidiverseChip(title: NSLocalizedString("KI-generiert", comment: ""), onDark: false)
                }
            }

            RepairFeedbackControl(entry:entry)
            if expanded {
                if let imageUrl = entry.imageUrl, let url = URL(string: imageUrl), !imageUrl.isEmpty {
                    CachedAsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().aspectRatio(contentMode: .fill)
                        default:
                            Rectangle().fill(AppColor.surfaceElevated)
                        }
                    }
                    .frame(height: 160)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if !entry.description.isEmpty {
                    Text(featureText("Bedeutung und mögliche Ursachen","Meaning and possible causes")).font(.headline)
                    Text(entry.description)
                        .font(.subheadline)
                        .foregroundColor(AppColor.textPrimary)
                }
                if !entry.solutionSteps.isEmpty {Text(featureText("Nächste Schritte","Next steps")).font(.headline)}
                Text(featureText("KI kann Fehler machen. Fahrzeug und Modell mit der Quelle abgleichen. Bei Bremsen, Akku oder Hochspannung eine Fachwerkstatt hinzuziehen.","AI can make mistakes. Check the vehicle and model against the source. For brakes, batteries or high voltage, consult a qualified workshop.")).font(.caption).foregroundColor(AppColor.textSecondary)
                ForEach(Array(entry.solutionSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.bold())
                            .foregroundColor(AppColor.onBrand)
                            .frame(width: 22, height: 22)
                            .background(AppColor.brandGradient)
                            .clipShape(Circle())
                        Text(step)
                            .font(.subheadline)
                            .foregroundColor(AppColor.textPrimary)
                    }
                }
                if let sourceUrl = entry.sourceUrl, let url = URL(string: sourceUrl), sourceUrl.hasPrefix("https://") {
                    Text(entry.checkedAtEpochMillis>0 ? featureText("Stand: ","As of: ")+Date(timeIntervalSince1970:Double(entry.checkedAtEpochMillis)/1000).formatted(date:.abbreviated,time:.omitted):featureText("Kein Prüfdatum hinterlegt.","No review date recorded.")).font(.caption).foregroundColor(AppColor.textSecondary)
                    Link("Quelle öffnen", destination: url)
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(AppColor.accent)
                }
            }
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }
}

private struct RepairFeedbackControl: View {
    let entry: RepairEntry
    @State private var busy=false
    @State private var reported=false
    @State private var message:String?
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Button(reported ? featureText("Fehlercode gemeldet","Error code reported") : featureText("Falschen Fehlercode / Inhalt melden","Report incorrect error code / content")) {
                busy=true
                Task { defer{busy=false};do {
                    _=try await Functions.functions(region:"europe-west3").httpsCallable("submitContentReport").call(["targetType":"repair","targetId":entry.id,"reason":"Bitte Zuordnung, Fehlercode und Beschreibung prüfen: \(entry.errorCode)"])
                    reported=true;message=featureText("Der Admin prüft deinen Hinweis. Der Eintrag bleibt bis zur Entscheidung verfügbar.","The admin will review your report. The entry remains available until a decision.")
                }catch{message=featureText(error.localizedDescription,"The report could not be submitted.")} }
            }.disabled(busy||reported||entry.id.isEmpty)
            if let message { Text(message).font(.caption).foregroundColor(AppColor.textSecondary) }
        }
    }
}
