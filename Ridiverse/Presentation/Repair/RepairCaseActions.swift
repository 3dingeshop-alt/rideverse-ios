import SwiftUI

/// Unter der ersten Einschätzung: genauer nachforschen lassen und sagen, ob es geholfen hat. Daraus lernt die KI für alle.
struct RepairCaseActions: View {
    let caseId: String
    @EnvironmentObject private var auth: AuthViewModel
    @State private var needsAd = false
    @State private var research: AiResearch?
    @State private var researching = false
    @State private var vote: Bool?
    @State private var voting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            if let research {
                Divider()
                Label(featureText("Im Netz nachgesehen", "Checked online"), systemImage: "globe")
                    .font(.subheadline.weight(.heavy)).foregroundColor(AppColor.accent)
                Text(research.answer).font(.subheadline).foregroundColor(AppColor.textPrimary).textSelection(.enabled)
                ForEach(research.sources) { source in
                    Link(destination: source.url) {
                        Label(source.title, systemImage: "link").font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                    }.tint(AppColor.accent)
                }
            } else {
                Button { Task { await investigate() } } label: {
                    HStack(spacing: RVSpacing.s) {
                        if researching { ProgressView().tint(AppColor.accent) } else { Image(systemName: "magnifyingglass") }
                        Text(researching ? featureText("Suche läuft, das kann eine Minute dauern …", "Searching, this can take a minute …")
                                         : featureText("Genauer nachforschen", "Look into it further"))
                    }
                    .font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                }
                .buttonStyle(RVPressStyle()).disabled(researching)
            }
            if needsAd, research == nil, let user = auth.currentUser {
                Button(AiExtraByAd.title) { Task { await investigate(adUser: user) } }
                    .font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent).disabled(researching)
            }
            Text(vote == nil ? featureText("Hat das geholfen?", "Did this help?")
                             : featureText("Danke! Das hilft auch anderen mit demselben Problem.", "Thanks! This also helps others with the same problem."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            HStack(spacing: RVSpacing.s) {
                voteButton(true, "hand.thumbsup", featureText("Ja", "Yes"))
                voteButton(false, "hand.thumbsdown", featureText("Nein", "No"))
            }
            if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
        }
    }

    private func voteButton(_ helped: Bool, _ icon: String, _ title: String) -> some View {
        let selected = vote == helped
        return Button { Task { await send(helped) } } label: {
            Label(title, systemImage: selected ? icon + ".fill" : icon)
                .font(.subheadline.weight(.bold)).foregroundColor(selected ? AppColor.accent : AppColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? AppColor.accentSoft : AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle()).disabled(voting || selected)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func investigate(adUser: User? = nil) async {
        guard !researching else { return }
        researching = true
        error = nil
        defer { researching = false }
        needsAd = false
        do {
            if let adUser {
                research = try await AiExtraByAd.run(user: adUser) { try await AiRepository.shared.researchCase(id: caseId, adNonce: $0) }
            } else {
                research = try await AiRepository.shared.researchCase(id: caseId)
            }
        } catch {
            self.error = error.aiMessage
            needsAd = (error as? AiApiError)?.reason == "DAILY"
        }
    }

    private func send(_ helped: Bool) async {
        guard !voting else { return }
        voting = true
        error = nil
        defer { voting = false }
        do {
            try await AiRepository.shared.rateCase(id: caseId, helped: helped)
            vote = helped
        } catch { self.error = error.aiMessage }
    }
}
