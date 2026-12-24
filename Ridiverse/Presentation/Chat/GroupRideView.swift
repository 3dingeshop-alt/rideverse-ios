import SwiftUI
import CoreLocation

/// Vollbild der laufenden Gruppenfahrt: Karte mit den Mitfahrern, unten große Knöpfe für Funk und Ende (mit Handschuhen bedienbar).
/// Schließen beendet nichts: Standort und Funk laufen weiter, `GroupActivityBanner` zeigt das an.
struct GroupRideView: View {
    let groupId: String
    let groupName: String

    @ObservedObject private var center = GroupRideCenter.shared
    @StateObject private var voice: GroupVoiceViewModel
    @State private var recenter = 0
    @State private var target: CLLocationCoordinate2D?
    @State private var confirmsLeave = false
    @Environment(\.dismiss) private var dismiss

    private static let buttonSize: CGFloat = 76

    init(groupId: String, groupName: String) {
        self.groupId = groupId
        self.groupName = groupName
        _voice = StateObject(wrappedValue: GroupVoiceViewModel(groupId: groupId))
    }

    private var riders: [GroupRider] { center.ride?.riders ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack(alignment: .topTrailing) {
                RVMapView(pins: pins, showsUser: true, recenterToken: recenter, center: target)
                RVIconButton(icon: "location.fill", label: featureText("Zu meinem Standort", "Go to my location")) { target = nil; recenter += 1 }
                    .padding(RVSpacing.m)
            }
            panel
        }
        .background(AppColor.background.ignoresSafeArea())
        .toast($center.notice, isError: true)
        .toast($voice.toast, isError: true)
        .task { await voice.load() }
        .onAppear { center.mapVisible = true }
        .onDisappear { center.mapVisible = false }
        .onChange(of: voice.session.endReason) { reason in if reason != nil { voice.noteEnd() } }
        // Fahrt zu Ende (Starter, Zeit oder selbst verlassen).
        .onChange(of: center.groupId) { id in if id != groupId { dismiss() } }
        .confirmationDialog(featureText("Gruppenfahrt verlassen?", "Leave the group ride?"), isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button(featureText("Verlassen", "Leave"), role: .destructive) { center.leave() }
            if center.ride?.isStarter == true {
                Button(featureText("Für alle beenden", "End for everyone"), role: .destructive) { center.leave(endForAll: true) }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Dein Standort wird danach nicht mehr geteilt. Der Funk läuft weiter, bis du ihn verlässt.", "Your location is no longer shared after that. Voice chat keeps running until you leave it."))
        }
        .rideverseAppearance()
    }

    // MARK: Kopf

    private var header: some View {
        HStack(spacing: RVSpacing.m) {
            RVIconButton(icon: "chevron.down", label: featureText("Karte schließen, Fahrt läuft weiter", "Close map, ride continues")) { dismiss() }
            VStack(alignment: .leading, spacing: 2) {
                Text(groupName).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(status).font(.caption).foregroundColor(center.offline || center.needsPreciseLocation ? AppColor.warning : AppColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
    }

    private var status: String {
        if center.offline { return featureText("Kein Netz – Positionen sind nicht aktuell", "No connection – positions are out of date") }
        if center.needsPreciseLocation { return featureText("„Genauer Standort“ ist in iOS aus – die anderen sehen dich nicht", "“Precise Location” is off in iOS – the others can't see you") }
        if center.insideZone { return featureText("Private Zone – dein Standort wird gerade nicht geteilt", "Private zone – your location is not shared right now") }
        let end = center.ride?.endsAt.formatted(date: .omitted, time: .shortened) ?? ""
        return featureText("\(riders.count + 1) dabei · endet spätestens um \(end)", "\(riders.count + 1) riding · ends by \(end)")
    }

    // MARK: Karte

    private var pins: [RVMapPin] {
        riders.compactMap { rider in
            guard let coordinate = rider.coordinate else { return nil }
            return RVMapPin(id: "groupride-" + rider.id, coordinate: coordinate, title: rider.displayName,
                            subtitle: rider.capturedAt?.formatted(date: .omitted, time: .shortened) ?? "", symbol: "figure.outdoor.cycle", tint: UIColor(AppColor.accent))
        }
    }

    // MARK: Bedienfläche

    private var panel: some View {
        VStack(spacing: RVSpacing.m) {
            if riders.isEmpty {
                Text(featureText("Noch fährt niemand sonst mit.", "Nobody else has joined yet."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: RVSpacing.m) { ForEach(riders) { riderButton($0) } }
                        .padding(.horizontal, RVSpacing.l)
                }
            }
            HStack(alignment: .top, spacing: RVSpacing.xxl) {
                if voice.isConnected {
                    labeled(voice.session.micOn ? featureText("Mikro an", "Mic on") : featureText("Stumm", "Muted")) { VoiceMicButton(voice: voice, size: Self.buttonSize) }
                    labeled(GroupVoiceStatus.text(voice.session)) { VoiceLeaveButton(voice: voice, size: Self.buttonSize) }
                } else if voice.availability == .ready {
                    labeled(featureText("Funk", "Voice chat")) {
                        bigButton(icon: "antenna.radiowaves.left.and.right", foreground: AppColor.onBrand, background: AnyShapeStyle(AppColor.brandGradient), loading: voice.isJoining,
                                  label: featureText("Funk beitreten", "Join voice chat")) { Task { await voice.join(groupName: groupName) } }
                            .disabled(voice.isJoining)
                    }
                }
                labeled(featureText("Fahrt", "Ride")) {
                    bigButton(icon: "stop.fill", foreground: AppColor.error, background: AnyShapeStyle(AppColor.surfaceRaised), loading: false,
                              label: featureText("Gruppenfahrt verlassen", "Leave group ride")) { confirmsLeave = true }
                }
            }
            if case .limit(let reason) = voice.availability, !voice.isConnected {
                Text(GroupVoiceError(reason: reason).errorDescription ?? "").font(.caption).foregroundColor(AppColor.textSecondary)
                    .multilineTextAlignment(.center).padding(.horizontal, RVSpacing.l)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RVSpacing.l)
        .background(AppColor.background)
    }

    /// Antippen zeigt die Person auf der Karte.
    private func riderButton(_ rider: GroupRider) -> some View {
        Button {
            guard let coordinate = rider.coordinate else { return }
            target = coordinate
            recenter += 1
        } label: {
            VStack(spacing: RVSpacing.xs) {
                AuthorAvatar(avatarUrl: rider.avatarUrl, username: rider.displayName, size: 48)
                    .opacity(rider.coordinate == nil ? 0.5 : 1)
                Text(rider.displayName).font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(distance(rider)).font(.caption2).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            .frame(width: 72)
        }
        .buttonStyle(RVPressStyle())
        .accessibilityElement(children: .combine)
    }

    private func distance(_ rider: GroupRider) -> String {
        guard let point = rider.coordinate else { return featureText("kein Standort", "no location") }
        guard let here = center.here else { return rider.capturedAt?.formatted(date: .omitted, time: .shortened) ?? "" }
        let meters = here.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
        return meters < 950 ? "\(Int((meters / 50).rounded()) * 50) m" : String(format: "%.1f km", locale: Locale.current, meters / 1000)
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: RVSpacing.xs) {
            content()
            Text(title).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 96)
    }

    private func bigButton(icon: String, foreground: Color, background: AnyShapeStyle, loading: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if loading { ProgressView().tint(foreground) }
                else { Image(systemName: icon).font(.system(size: Self.buttonSize * 0.4, weight: .semibold)).foregroundColor(foreground) }
            }
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .background(background, in: Circle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(label)
    }
}
