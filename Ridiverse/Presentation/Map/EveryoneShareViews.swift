import SwiftUI

/// Vollbild vor „Alle“: sagt klar, dass Fremde einen sehen. Eingeschaltet wird nur durch drei Sekunden Gedrückthalten.
struct EveryoneConfirmView: View {
    @ObservedObject private var share = LiveShare.shared
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        VStack(spacing: RVSpacing.xl) {
            ScrollView {
                VStack(spacing: RVSpacing.xl) {
                    Image(systemName: "eye.trianglebadge.exclamationmark.fill")
                        .font(.system(size: 64)).foregroundColor(AppColor.warning)
                        .padding(.top, RVSpacing.xxxl).accessibilityHidden(true)
                    Text(featureText("Fremde können sehen, wo du fährst", "Strangers can see where you ride"))
                        .font(RVType.display).multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: RVSpacing.l) {
                        fact("person.3.fill", featureText("Alle in Deutschland, die RideVerse haben – mit deinem Namen und Bild.",
                                                         "Everyone in Germany who has RideVerse – with your name and picture."))
                        fact("scope", featureText("Nur ungefähr (500 m) und einige Minuten verzögert. Start und Ziel bleiben verborgen.",
                                                  "Only approximately (500 m) and a few minutes delayed. Start and destination stay hidden."))
                        fact("house.fill", featureText("In deiner privaten Zone sieht dich niemand. Dafür kennt unser Server die Zone, solange „Alle“ läuft.",
                                                      "Nobody sees you inside your private zone. For this our server knows the zone while “Everyone” is on."))
                        fact("timer", featureText("Endet mit der Fahrt, spätestens nach 2 Stunden. Danach sehen dich deine Freunde weiter live.",
                                                  "Ends with the ride, after 2 hours at the latest. After that your friends keep seeing you live."))
                    }
                }
            }
            HoldToConfirmButton(title: featureText("3 Sekunden halten: Alle sehen mich", "Hold 3 seconds: everyone sees me"), busy: busy) {
                busy = true
                Task {
                    _ = await share.startEveryone()
                    busy = false
                    dismiss()
                }
            }
            Button { dismiss() } label: {
                Text(featureText("Lieber nicht", "Better not")).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
            }
            .buttonStyle(RVPressStyle()).disabled(busy)
        }
        .padding(RVSpacing.xl)
        .foregroundColor(AppColor.textPrimary)
        .background(RVBackdrop())
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            RVIconTile(icon: icon, tint: AppColor.warning, size: 36)
            Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// Löst erst nach drei Sekunden Gedrückthalten aus; Loslassen bricht ab.
private struct HoldToConfirmButton: View {
    let title: String
    let busy: Bool
    let onConfirm: () -> Void
    private static let holdSeconds = 3.0
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            AppColor.error.opacity(0.3)
            GeometryReader { proxy in
                AppColor.error.frame(width: proxy.size.width * progress)
            }
            if busy {
                ProgressView().tint(.white)
            } else {
                Text(title).font(.headline).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.center).padding(.horizontal, RVSpacing.m)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 60)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: Self.holdSeconds, maximumDistance: 40, perform: {
            RVHaptic.success()
            onConfirm()
        }, onPressingChanged: { pressing in
            withAnimation(pressing ? .linear(duration: Self.holdSeconds) : .easeOut(duration: RVMotion.short)) { progress = pressing ? 1 : 0 }
        })
        .allowsHitTesting(!busy)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityHint(featureText("Doppeltippen und drei Sekunden halten", "Double-tap and hold for three seconds"))
    }
}

/// Dauerhafter Hinweis über allen Bereichen, solange „Alle“ läuft. Ein Tipp schaltet aus.
struct EveryoneShareBanner: View {
    @ObservedObject private var share = LiveShare.shared

    var body: some View {
        if share.everyone || share.stopUnconfirmed {
            HStack(spacing: RVSpacing.s) {
                Image(systemName: "eye.fill")
                Text(label).font(.footnote.weight(.semibold)).lineLimit(2)
                Spacer(minLength: RVSpacing.s)
                if share.everyone {
                    Button { share.stopEveryone() } label: {
                        Text(featureText("Aus", "Off")).font(.footnote.weight(.bold))
                            .padding(.horizontal, RVSpacing.l).frame(minHeight: 36)
                            .background(Color.black.opacity(0.85), in: Capsule()).foregroundColor(.white)
                    }
                    .buttonStyle(RVPressStyle())
                    .accessibilityLabel(featureText("„Alle“ ausschalten", "Turn off “Everyone”"))
                }
            }
            .foregroundColor(.black)
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xs)
            .background(AppColor.warning.ignoresSafeArea(edges: .top))
        }
    }

    private var label: String {
        if !share.everyone { return featureText("Kein Netz – „Alle“ wird noch ausgeschaltet", "No connection – still turning off “Everyone”") }
        let end = share.everyoneUntil.map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
        return featureText("Alle können dich sehen – bis ", "Everyone can see you – until ") + end
    }
}
