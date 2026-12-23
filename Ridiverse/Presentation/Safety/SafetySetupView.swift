import SwiftUI

/// SOS einrichten: ein Schritt nach dem anderen, je Schritt ein Knopf. Zustimmen → Kontakt → Erlauben → fertig.
/// Welcher Schritt dran ist, ergibt sich allein aus dem gespeicherten Stand; alles Weitere liegt in `SafetySetupMoreView`.
struct SafetySetupView: View {
    @ObservedObject var vm: SafetyViewModel
    @StateObject private var permissions = SafetyPermissionSetup()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.rvPageVisible) private var pageVisible
    @State private var guardianEmail = ""
    @State private var showCode = false
    @State private var showFriends = false
    @State private var showScanner = false
    @State private var askingPermissions = false
    /// Bis der Stand gelesen ist, gilt der Schritt als erledigt – sonst blitzt er bei jedem Öffnen auf.
    @State private var permissionsLoaded = false
    @AppStorage("rideverse.sos.askedAllPermissions") private var askedPermissions = false
    @AppStorage("rideverse.sos.permissionsLater") private var permissionsLater = false
    @AppStorage(AppSwitches.sosKey) private var sosOn = true
    @AppStorage(AppSwitches.locationKey) private var locationOn = true

    private enum Step: Int { case guardian, consent, contact, permissions, done }

    private var contacts: [[String: Any]] { vm.safety.featureRows("contacts") }
    private var confirmed: Bool { contacts.contains { $0.featureString("status") == "CONFIRMED" } }
    /// Den Systemalarm gibt es erst ab iOS 26; davor zählt er nicht.
    private var alarmReady: Bool { !SystemSafetyAlarm.isSupported || permissions.alarm }
    private var permissionsReady: Bool { !permissionsLoaded || (permissions.notifications && alarmReady && (permissions.locationGranted || !locationOn)) }

    private var step: Step {
        if !vm.safety.featureBool("profileReady") { return .guardian }
        if !vm.safety.featureBool("consentAccepted") { return .consent }
        if !confirmed { return .contact }
        if !permissionsReady && !permissionsLater { return .permissions }
        return .done
    }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.xl) {
                if vm.safety.isEmpty {
                    loading
                } else {
                    SafetySetupProgress(done: finishedSteps)
                    if !sosOn { switchedOff }
                    currentStep
                        .id(step)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    links
                }
                legalLinks(vm.postal)
            }
            .padding(RVSpacing.xl)
            .animation(RVMotion.settle, value: step)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("SOS einrichten", "Set up SOS")).navigationBarTitleDisplayMode(.inline)
        .task {
            await permissions.refresh()
            permissionsLoaded = true
            if vm.safety.isEmpty { await vm.refresh() }
        }
        // Wartet jemand auf „Annehmen“, springt die Seite von selbst weiter.
        .task(id: waitingForContact && pageVisible) {
            guard waitingForContact && pageVisible else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 10_000_000_000) } catch { return }
                try? await vm.refreshNow()
            }
        }
        .onChange(of: step) { value in if value == .done { RVHaptic.success() } }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await permissions.refresh() } } }
        .refreshable { await vm.refresh(); await permissions.refresh() }
        .sheet(isPresented: $showCode, onDismiss: { Task { await vm.refresh() } }) { SafetyContactCodeView(vm: vm) }
        .sheet(isPresented: $showFriends) { SafetyFriendPickerView(vm: vm) }
        .sheet(isPresented: $showScanner) {
            QRScannerSheet(hint: featureText("Code der anderen Person scannen", "Scan the other person's code")) { value in
                if let code = URLComponents(string: value)?.queryItems?.first(where: { $0.name == "code" })?.value { SafetyContactRouter.shared.open(code: code) }
                else { vm.message = featureText("Das ist kein RideVerse-Kontaktcode.", "This is not a RideVerse contact code.") }
            }
        }
        .offlineSOSChoice(when: vm.safety.featureBool("consentAccepted"))
        .toast($vm.message)
    }

    private var waitingForContact: Bool { step == .contact && !contacts.isEmpty }

    private var finishedSteps: Int {
        switch step {
        case .guardian, .consent: return 0
        case .contact: return 1
        case .permissions: return 2
        case .done: return 3
        }
    }

    @ViewBuilder private var currentStep: some View {
        switch step {
        case .guardian: guardianStep
        case .consent: consentStep
        case .contact: contactStep
        case .permissions: permissionStep
        case .done: doneStep
        }
    }

    // MARK: Schritte

    private var guardianStep: some View {
        SafetySetupStep(icon: "figure.and.child.holdinghands", tint: AppColor.secondary, title: featureText("Erst die Eltern fragen", "Ask your parents first"),
                        text: featureText("Eine sorgeberechtigte Person muss zustimmen. Wir schicken ihr eine E-Mail.", "A legal guardian has to agree. We send them an email.")) {
            TextField(featureText("E-Mail der sorgeberechtigten Person", "Guardian email"), text: $guardianEmail)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            Button(featureText("Zustimmung anfragen", "Request consent")) {
                Task { await vm.perform { _ = try await vm.call("inviteSafetyGuardian", ["email": guardianEmail]); vm.message = featureText("Einladung gesendet.", "Invitation sent.") } }
            }
            .buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || !guardianEmail.contains("@"))
        }
    }

    /// Der Einwilligungstext bleibt vollständig; der Knopf darunter ist die ausdrückliche Zustimmung.
    private var consentStep: some View {
        SafetySetupStep(icon: "hand.raised.fill", tint: AppColor.accent, title: featureText("Darf SOS Hilfe holen?", "May SOS get help?"),
                        text: featureText("Ein Tipp auf SOS – deine Kontakte wissen, wo du bist.", "One tap on SOS – your contacts know where you are.")) {
            Text(featureText("Ich willige ausdrücklich ein, dass RideVerse meine Sicherheitsmeldung, mögliche Sturzhinweise, meinen Namen und die letzte Position für bis zu 120 Minuten an meine bestätigten Kontakte weitergibt. Ich kann die Freigabe beenden.",
                             "I explicitly consent to RideVerse sharing my safety alert, possible fall indication, name and latest location with my confirmed contacts for up to 120 minutes. I can stop sharing."))
                .font(.footnote).foregroundColor(AppColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            Button { Task { await accept() } } label: { label(featureText("Ja, ich willige ein", "Yes, I consent"), busy: vm.busy) }
                .buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy)
        }
    }

    private var contactStep: some View {
        SafetySetupStep(icon: waitingForContact ? "hourglass" : "person.2.fill", tint: AppColor.success,
                        title: waitingForContact ? featureText("Fast geschafft", "Almost there") : featureText("Wer soll dir helfen?", "Who should help you?"),
                        text: waitingForContact ? featureText("Die Person muss in RideVerse nur noch „Annehmen“ tippen.", "The person just has to tap “Accept” in RideVerse.")
                                                : featureText("Scanne den Code auf dem Handy der anderen Person.", "Scan the code on the other person's phone.")) {
            ForEach(contacts, id: \.featureIdentity) { contact in
                Label(contact.featureString("email"), systemImage: "clock").font(.subheadline).lineLimit(1).foregroundColor(AppColor.textSecondary)
            }
            Button { showScanner = true } label: { Label(featureText("Code scannen", "Scan code"), systemImage: "qrcode.viewfinder") }
                .buttonStyle(SafetyPrimaryStyle())
            HStack(spacing: RVSpacing.s) {
                secondary(featureText("Freund wählen", "Pick a friend"), "person.badge.plus") { showFriends = true }
                secondary(featureText("Mein Code", "My code"), "qrcode") { showCode = true }
            }
        }
    }

    private var permissionStep: some View {
        SafetySetupStep(icon: "bell.and.waves.left.and.right.fill", tint: AppColor.warning, title: featureText("Noch schnell erlauben", "Just allow this"),
                        text: opensSettings ? (SystemSafetyAlarm.isSupported
                                                  ? featureText("In den Einstellungen Mitteilungen, Standort und Wecker einschalten.", "Turn on notifications, location and alarms in Settings.")
                                                  : featureText("In den Einstellungen Mitteilungen und Standort einschalten.", "Turn on notifications and location in Settings."))
                                            : featureText("Tippe bei jeder Frage auf „Erlauben“.", "Tap “Allow” on every question.")) {
            HStack(alignment: .top, spacing: RVSpacing.s) {
                permission(featureText("Mitteilungen", "Notifications"), "bell.fill", permissions.notifications)
                if locationOn { permission(featureText("Standort", "Location"), "location.fill", permissions.locationGranted) }
                if SystemSafetyAlarm.isSupported { permission(featureText("Wecker", "Alarm"), "alarm.fill", permissions.alarm) }
            }.frame(maxWidth: .infinity)
            Button { allow() } label: {
                label(opensSettings ? featureText("Einstellungen öffnen", "Open settings") : featureText("Alles erlauben", "Allow all"), busy: askingPermissions)
            }
            .buttonStyle(SafetyPrimaryStyle()).disabled(askingPermissions)
            Button(featureText("Später", "Later")) { permissionsLater = true }
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, minHeight: 44).disabled(askingPermissions)
        }
    }

    private var doneStep: some View {
        SafetySetupStep(icon: "checkmark.seal.fill", tint: AppColor.success, title: featureText("Fertig!", "All set!"),
                        text: featureText("Ein Tipp auf SOS genügt. Kein Ersatz für 112.", "One tap on SOS is enough. Not a replacement for emergency services.")) {
            secondary(featureText("Noch ein Kontakt", "Another contact"), "qrcode.viewfinder") { showScanner = true }
            HStack(spacing: RVSpacing.s) {
                secondary(featureText("Freund wählen", "Pick a friend"), "person.badge.plus") { showFriends = true }
                secondary(featureText("Mein Code", "My code"), "qrcode") { showCode = true }
            }
            if !permissionsReady {
                Button { permissionsLater = false } label: {
                    Label(featureText("Erlaubnisse fehlen noch", "Permissions still missing"), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.warning).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }

    // MARK: Bausteine

    private var loading: some View {
        VStack(spacing: RVSpacing.l) {
            if vm.busy {
                ProgressView().tint(AppColor.accent)
            } else {
                Button(featureText("Erneut laden", "Reload")) { Task { await vm.refresh() } }.buttonStyle(SafetyPrimaryStyle())
            }
        }.frame(maxWidth: .infinity, minHeight: 240)
    }

    private var switchedOff: some View {
        Button { sosOn = true } label: {
            Label(featureText("SOS ist aus – hier einschalten", "SOS is off – turn it on here"), systemImage: "power")
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error).frame(maxWidth: .infinity, minHeight: 44)
        }.rvCard(padding: RVSpacing.s)
    }

    private var links: some View {
        VStack(spacing: 0) {
            NavigationLink { SafetyContactInboxView() } label: {
                RVListRow(icon: "person.crop.circle.badge.checkmark", title: featureText("Code eingeben", "Enter code"),
                          subtitle: featureText("Selbst Notfallkontakt sein", "Be a contact yourself"))
            }.buttonStyle(.plain)
            RVDivider()
            NavigationLink { SafetySetupMoreView(vm: vm) } label: {
                RVListRow(icon: "slider.horizontal.3", title: featureText("Mehr Einstellungen", "More settings"),
                          subtitle: featureText("Kontakte, Name, Klingeln, Ein/Aus", "Contacts, name, ringing, on/off"))
            }.buttonStyle(.plain)
        }
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    @ViewBuilder private func label(_ title: String, busy: Bool) -> some View {
        if busy { ProgressView().tint(AppColor.onBrand) } else { Text(title) }
    }

    private func secondary(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }.buttonStyle(RVPressStyle())
    }

    private func permission(_ title: String, _ icon: String, _ granted: Bool) -> some View {
        VStack(spacing: RVSpacing.xs) {
            RVIconTile(icon: granted ? "checkmark" : icon, tint: granted ? AppColor.success : AppColor.textSecondary, size: 48)
            Text(title).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    // MARK: Aktionen

    /// Schon einmal gefragt: Nur die Einstellungen helfen – außer der Wecker wurde noch nie abgefragt.
    private var opensSettings: Bool { askedPermissions && !SystemSafetyAlarm.isUndetermined }

    private func allow() {
        if opensSettings {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            return
        }
        askingPermissions = true
        Task {
            await permissions.requestAll()
            askedPermissions = true
            askingPermissions = false
        }
    }

    /// Zustimmung speichern; das Klingeln bei SOS der Kontakte und das SOS ohne Empfang sind damit gleich an.
    private func accept() async {
        await vm.perform {
            _ = try await vm.call("saveSafetyPreferences", ["consentVersion": "safety-de-v2"])
            _ = try await vm.call("saveEmergencyAlertPreference", ["enabled": true])
            try await vm.refreshNow()
        }
        if OfflineSOS.shared.enabled { await OfflineSOS.shared.setSending(true) }
    }
}

/// Drei Punkte mit Häkchen: Wie weit bin ich?
private struct SafetySetupProgress: View {
    let done: Int
    private static let total = 3

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            ForEach(0..<Self.total, id: \.self) { index in
                ZStack {
                    Circle().fill(index < done ? AppColor.success : (index == done ? AppColor.pulse : AppColor.surfaceRaised))
                    if index < done {
                        Image(systemName: "checkmark").font(.subheadline.weight(.black)).foregroundColor(AppColor.onVerifiedGreen)
                    } else {
                        Text("\(index + 1)").font(.subheadline.weight(.black)).foregroundColor(index == done ? AppColor.onBrand : AppColor.textSecondary)
                    }
                }
                .frame(width: 34, height: 34)
                if index < Self.total - 1 {
                    Capsule().fill(index < done ? AppColor.success : AppColor.surfaceRaised).frame(height: 4)
                }
            }
        }
        .animation(RVMotion.settle, value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(featureText("\(done) von \(Self.total) Schritten erledigt", "\(done) of \(Self.total) steps done"))
    }
}

/// Ein Schritt: großes Symbol, das einmal hereinfedert, kurzer Titel, ein Satz, darunter die Knöpfe.
private struct SafetySetupStep<Content: View>: View {
    let icon: String
    let tint: Color
    let title: String
    let text: String
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: RVSpacing.l) {
            Image(systemName: icon)
                .font(.system(size: 52, weight: .bold)).foregroundColor(tint)
                .frame(width: 116, height: 116)
                .background(tint.opacity(0.18), in: Circle())
                .scaleEffect(shown || reduceMotion ? 1 : 0.5)
                .rotationEffect(.degrees(shown || reduceMotion ? 0 : -14))
                .accessibilityHidden(true)
            Text(title).font(RVType.display).multilineTextAlignment(.center)
            Text(text).font(.body).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            content
        }
        .frame(maxWidth: .infinity)
        .rvCard(padding: RVSpacing.xl)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.5)) { shown = true } }
    }
}
