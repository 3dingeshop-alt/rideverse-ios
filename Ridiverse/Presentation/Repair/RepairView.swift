import SwiftUI

/// Werkstatt-Hilfe: erst groß antippen, worum es geht (Fehlercode, Problem, Nachschlagen), dann so wenig tippen wie möglich.
struct RepairView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = RepairViewModel()
    @State private var mode: Mode = .lookup
    @State private var showAssistant = false
    /// Marke und Modell nur zeigen, solange sie fehlen oder geändert werden sollen.
    @State private var editingVehicle = true

    enum Mode: CaseIterable, Identifiable {
        case lookup, problem, database
        var id: Self { self }
        var symbol: String {
            switch self {
            case .lookup: return "exclamationmark.triangle.fill"
            case .problem: return "wrench.and.screwdriver.fill"
            case .database: return "books.vertical.fill"
            }
        }
        var title: String {
            switch self {
            case .lookup: return featureText("Fehlercode", "Error code")
            case .problem: return featureText("Etwas kaputt", "Something broke")
            case .database: return featureText("Stöbern", "Browse")
            }
        }
    }

    var body: some View {
        ZStack {
            RVBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    modeTiles
                    assistantButton
                    switch mode {
                    case .lookup: lookupSection
                    case .problem: problemSection
                    case .database: databaseSection
                    }
                    Label(featureText("KI kann Fehler machen.", "AI can make mistakes."), systemImage: "info.circle")
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                .padding(RVSpacing.l)
            }
        }
        .navigationDestination(isPresented: $showAssistant) { AiChatView() }
        .task {
            if let user = auth.currentUser { await vm.prefill(user: user) }
            editingVehicle = vm.lookupBrand.isEmpty || vm.lookupModel.isEmpty
            await vm.load()
        }
    }

    // MARK: - Auswahl

    private var modeTiles: some View {
        HStack(spacing: RVSpacing.s) {
            ForEach(Mode.allCases) { option in
                let selected = mode == option
                Button {
                    RVHaptic.light()
                    mode = option
                } label: {
                    VStack(spacing: RVSpacing.s) {
                        Image(systemName: option.symbol).font(.title)
                        Text(option.title).font(.footnote.weight(.heavy)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    }
                    .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 100)
                    .background(selected ? AppColor.pulse : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                }
                .buttonStyle(RVPressStyle(scale: 0.95))
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private var assistantButton: some View {
        Button { showAssistant = true } label: {
            RVListRow(icon: "sparkles", title: featureText("KI-Chat", "AI chat"), subtitle: featureText("Fragen oder Foto schicken", "Ask or send a photo"))
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func stepTitle(_ number: Int, _ title: String) -> some View {
        HStack(spacing: RVSpacing.s) {
            Text("\(number)").font(.footnote.weight(.heavy)).foregroundColor(AppColor.onBrand)
                .frame(width: 26, height: 26)
                .background(AppColor.pulse, in: Circle())
            Text(title).font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary)
        }
    }

    // MARK: - Fehlercode

    @ViewBuilder private var lookupSection: some View {
        if vm.isLookingUp, let status = vm.lookupStatus {
            HStack(alignment: .top, spacing: RVSpacing.m) {
                ProgressView().tint(AppColor.accent)
                Text(status).font(.footnote).foregroundColor(AppColor.accent)
            }
            .padding(RVSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        stepTitle(1, featureText("Dein Fahrzeug", "Your vehicle"))
        vehicleBlock
        stepTitle(2, featureText("Code vom Display", "Code on the display"))
        TextField("E02", text: $vm.lookupCode)
            .font(.largeTitle.weight(.heavy).monospaced())
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { Task { await vm.lookup() } }
            .foregroundColor(AppColor.textPrimary)
            .frame(minHeight: 76)
            .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .accessibilityLabel(featureText("Fehlercode", "Error code"))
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
            RepairEntryCard(entry: result, expanded: true).id(result.id)
        }
        recentLookups
    }

    @ViewBuilder private var vehicleBlock: some View {
        if editingVehicle || vm.lookupBrand.isEmpty && vm.lookupModel.isEmpty {
            VehicleCategorySingleSelectRow(selected: $vm.lookupCategory)
            RidiverseTextField(label: "Marke", text: $vm.lookupBrand, capitalization: .words)
            RidiverseTextField(label: "Modell", text: $vm.lookupModel, capitalization: .words)
        } else {
            Button { editingVehicle = true } label: {
                RVListRow(icon: "checkmark.circle.fill", title: vm.lookupBrand + " " + vm.lookupModel,
                          subtitle: vm.lookupCategory.localizedLabel + " · " + featureText("Antippen zum Ändern", "Tap to change"),
                          tint: AppColor.success)
            }
            .buttonStyle(RVPressStyle(scale: 0.98))
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
    }

    @ViewBuilder private var recentLookups: some View {
        if !vm.matchingRecent.isEmpty {
            HStack {
                Text(featureText("Zuletzt", "Recent")).font(.subheadline.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                Spacer()
                Button(featureText("Verlauf löschen", "Clear history")) { vm.clearRecent() }.font(.caption)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RVSpacing.s) {
                    ForEach(vm.matchingRecent) { item in
                        Button { editingVehicle = false; Task { await vm.repeatLookup(item) } } label: {
                            VStack(spacing: 2) {
                                Text(item.code).font(.title3.weight(.heavy).monospaced()).foregroundColor(AppColor.textPrimary)
                                Text(item.brand + " " + item.model).font(.caption2).foregroundColor(AppColor.textSecondary).lineLimit(1)
                            }
                            .frame(width: 108, height: 72)
                            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        }
                        .buttonStyle(RVPressStyle(scale: 0.95))
                        .disabled(vm.isLookingUp)
                    }
                }
            }
        }
    }

    // MARK: - Problem

    /// Symbol, kurze Kachel-Beschriftung und der Satz, der an die KI geht.
    private struct Symptom: Identifiable {
        let icon: String
        let title: String
        let text: String
        var id: String { icon + title }
    }

    private var symptoms: [Symptom] {
        let start = Symptom(icon: "power", title: featureText("Startet nicht", "Won't start"), text: featureText("Mein Fahrzeug startet nicht.", "My vehicle does not start."))
        let brakes = Symptom(icon: "exclamationmark.octagon.fill", title: featureText("Bremse", "Brakes"), text: featureText("Die Bremse funktioniert nicht richtig.", "The brake is not working properly."))
        let tyre = Symptom(icon: "circle.circle", title: featureText("Reifen", "Tyres"), text: featureText("Am Reifen stimmt etwas nicht.", "Something is wrong with the tyre."))
        let light = Symptom(icon: "lightbulb.fill", title: featureText("Licht", "Light"), text: featureText("Das Licht geht nicht.", "The light does not work."))
        let noise = Symptom(icon: "speaker.wave.3.fill", title: featureText("Geräusche", "Noises"), text: featureText("Beim Fahren höre ich ungewohnte Geräusche.", "I hear unusual noises while riding."))
        let category = vm.lookupCategory
        if VehicleCategory.electricGroup.contains(category) {
            let charge = Symptom(icon: "bolt.slash.fill", title: featureText("Lädt nicht", "Won't charge"), text: featureText("Der Akku lädt nicht.", "The battery does not charge."))
            let power = Symptom(icon: "gauge", title: featureText("Keine Leistung", "No power"), text: featureText("Die Leistung ist plötzlich viel schwächer.", "Power is suddenly much weaker."))
            return [start, charge, power, brakes, tyre, light]
        }
        if category.isClassic || category == .car {
            let stall = Symptom(icon: "engine.combustion.fill", title: featureText("Geht aus", "Stalls"), text: featureText("Der Motor geht während der Fahrt aus.", "The engine stalls while riding."))
            let power = Symptom(icon: "gauge", title: featureText("Zieht nicht", "No pull"), text: featureText("Der Motor zieht nicht richtig und hat wenig Leistung.", "The engine lacks power."))
            return [start, stall, power, brakes, light, noise]
        }
        return [brakes, tyre, noise, light]
    }

    @ViewBuilder private var problemSection: some View {
        stepTitle(1, featureText("Womit fährst du?", "What do you ride?"))
        // Mit Marke und Modell: Die KI merkt sich Fälle je Fahrzeug.
        vehicleBlock
        stepTitle(2, featureText("Was ist los?", "What's wrong?"))
        LazyVGrid(columns: [GridItem(.flexible(), spacing: RVSpacing.s), GridItem(.flexible(), spacing: RVSpacing.s)], spacing: RVSpacing.s) {
            ForEach(symptoms) { symptom in symptomTile(symptom) }
        }
        TextField(featureText("Oder selbst beschreiben …", "Or describe it yourself …"), text: $vm.problemText, axis: .vertical)
            .lineLimit(2...5)
            .foregroundColor(AppColor.textPrimary)
            .padding(RVSpacing.m)
            .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .onChange(of: vm.problemText) { value in if value.count > 500 { vm.problemText = String(value.prefix(500)) } }
        Button(featureText("Hinweis anzeigen", "Show hint")) { Task { await vm.askProblemHint() } }
            .buttonStyle(SafetyPrimaryStyle())
            .disabled(vm.hintLoading || vm.problemText.trimmingCharacters(in: .whitespacesAndNewlines).count < 8)
        if vm.hintLoading { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
        if let error = vm.hintError { Text(error).font(.footnote).foregroundColor(AppColor.error) }
        if vm.hintNeedsAd, let user = auth.currentUser {
            Button(AiExtraByAd.title) { Task { await vm.askProblemHint(adUser: user) } }.buttonStyle(SafetyPrimaryStyle())
        }
        if let hint = vm.hint {
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                Label(featureText("Erste Einschätzung", "First assessment"), systemImage: "sparkles")
                    .font(.subheadline.weight(.heavy)).foregroundColor(AppColor.accent)
                Text(hint.answer).font(.subheadline).foregroundColor(AppColor.textPrimary)
                Text(featureText("Grundlegende Einschätzung der KI. Sie kann sich irren und ersetzt keine Werkstatt.", "Basic AI assessment. It can be wrong and does not replace a workshop."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if let caseId = hint.caseId { RepairCaseActions(caseId: caseId).id(caseId) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rvCard()
        }
    }

    private func symptomTile(_ symptom: Symptom) -> some View {
        let selected = vm.problemText == symptom.text
        return Button {
            RVHaptic.light()
            vm.problemText = symptom.text
        } label: {
            HStack(spacing: RVSpacing.s) {
                RVIconTile(icon: symptom.icon, size: 36)
                Text(symptom.title).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                    .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(RVSpacing.m)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(selected ? AppColor.accentSoft : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(selected ? AppColor.pulse : Color.clear, lineWidth: 2))
        }
        .buttonStyle(RVPressStyle(scale: 0.96))
    }

    // MARK: - Datenbank

    @ViewBuilder private var databaseSection: some View {
        RVSearchField(placeholder: featureText("Code, Marke oder Modell", "Code, brand or model"), text: $vm.query)
        VehicleCategoryFilterMenu(selected: vm.vehicleFilter) { vm.vehicleFilter = $0 }
        if vm.isLoading && vm.entries.isEmpty {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxxl)
        } else if let error = vm.loadError, vm.entries.isEmpty {
            ErrorStateView(message: error) { Task { await vm.load() } }
        } else if vm.entries.isEmpty {
            EmptyStateView(message: NSLocalizedString("Keine Einträge gefunden. Nutze den Reiter „Fehlercode“, um einen neuen Code nachzuschlagen.", comment: ""), systemImage: "wrench")
        } else {
            LazyVStack(spacing: RVSpacing.s) {
                ForEach(vm.entries) { entry in
                    RepairEntryCard(entry: entry, expanded: false)
                }
            }
        }
    }
}
