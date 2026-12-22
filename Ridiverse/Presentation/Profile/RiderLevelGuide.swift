import SwiftUI

/// Oberste Karte der Level-Seite: eigene Plakette, Fortschritt und was als Nächstes kommt.
struct RiderProgressCard: View {
    let own: RiderOwn
    let profile: RiderProfile?

    private var nextStep: RiderStep? { own.steps.first { $0.level > own.level } }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            header
            ProgressView(value: own.fraction).tint(AppColor.accent)
            Text(progressText).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            if let hint = exampleText {
                Text(hint).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            if let step = nextStep { reward(step) }
            if own.earlierXp > 0 {
                Text(earlierText).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .rvCard()
        .padding(.horizontal, RVSpacing.l)
        .padding(.top, RVSpacing.m)
    }

    private var header: some View {
        HStack(spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Level \(own.level)").font(RVType.display).foregroundColor(AppColor.textPrimary)
                Text("\(own.xp) XP").font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            RiderPlateBadge(plate: profile?.plate ?? .steel, level: own.level)
        }
    }

    private var missing: Int? {
        guard let end = own.levelEnd else { return nil }
        return max(0, end - own.xp)
    }

    private var progressText: String {
        guard let missing else { return featureText("Höchstes Level erreicht", "Top level reached") }
        let next = own.level + 1
        return featureText("Noch \(missing) XP bis Level \(next)", "\(missing) XP to level \(next)")
    }

    /// Greifbares Beispiel statt nackter Zahl, z. B. „Das sind 3 Videos oder 4 Beiträge“.
    private var exampleText: String? {
        guard let missing, missing > 0 else { return nil }
        guard let videos = count(.video, missing), let posts = count(.post, missing) else { return nil }
        let videoText = videos == 1 ? featureText("1 Video", "1 video") : featureText("\(videos) Videos", "\(videos) videos")
        let postText = posts == 1 ? featureText("1 Beitrag", "1 post") : featureText("\(posts) Beiträge", "\(posts) posts")
        return featureText("Zum Beispiel ", "For example ") + videoText + featureText(" oder ", " or ") + postText
    }

    private func count(_ kind: RiderActionKind, _ missing: Int) -> Int? {
        guard let action = own.actions.first(where: { $0.kind == kind }), action.xp > 0 else { return nil }
        return (missing + action.xp - 1) / action.xp
    }

    private func reward(_ step: RiderStep) -> some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: "gift.fill").foregroundColor(AppColor.accent)
            Text(featureText("Als Nächstes", "Next up")).foregroundColor(AppColor.textSecondary)
            Spacer(minLength: 0)
            RiderStepReward(step: step)
        }
        .font(.footnote)
    }

    private var earlierText: String {
        featureText("Davon \(own.earlierXp) XP für deine früheren Beiträge", "Includes \(own.earlierXp) XP for your earlier posts")
    }
}

/// Vier Kacheln: was XP, Farbe, Titel und Abzeichen bedeuten.
struct RiderLevelLegend: View {
    private let columns = [GridItem(.flexible(), spacing: RVSpacing.s), GridItem(.flexible(), spacing: RVSpacing.s)]

    var body: some View {
        VStack(spacing: 0) {
            RVSectionHeader(title: featureText("So funktioniert es", "How it works"))
            LazyVGrid(columns: columns, spacing: RVSpacing.s) {
                tile("bolt.fill", "XP", featureText("Gibt es fürs Mitmachen", "Earned by taking part"))
                tile("paintpalette.fill", featureText("Farbe", "Color"), featureText("Je höher das Level, desto edler", "The higher your level, the finer"))
                tile("quote.bubble.fill", featureText("Titel", "Title"), featureText("Steht neben deinem Level", "Shown next to your level"))
                tile("rosette", featureText("Abzeichen", "Badges"), featureText("Für gefahrene Kilometer, ohne XP", "For distance ridden, no XP"))
            }
            .padding(.horizontal, RVSpacing.l)
            Text(featureText("Alles nur Schmuck: Ein Level bringt keine Vorteile.", "Just for looks: levels give no advantages."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RVSpacing.xl).padding(.top, RVSpacing.s)
        }
    }

    private func tile(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            RVIconTile(icon: icon, tint: AppColor.accent)
            Text(title).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
            Text(detail).font(.caption).foregroundColor(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(RVSpacing.m)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Der Weg nach oben: jede Station mit Level, nötigen XP und dem, was es dort Neues gibt.
struct RiderLevelPath: View {
    let own: RiderOwn

    var body: some View {
        let steps = own.steps
        let nextLevel = steps.first { $0.level > own.level }?.level
        return VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Dein Weg", "Your path"))
            RVGroup {
                ForEach(steps) { step in
                    row(step, isNext: step.level == nextLevel, isLast: step.id == steps.last?.id)
                }
            }
        }
    }

    private func row(_ step: RiderStep, isNext: Bool, isLast: Bool) -> some View {
        let reached = step.level <= own.level
        return HStack(spacing: RVSpacing.m) {
            marker(reached: reached, isNext: isNext, isLast: isLast)
            VStack(alignment: .leading, spacing: 1) {
                Text("Level \(step.level)").font(.body.weight(isNext ? .bold : .regular)).foregroundColor(AppColor.textPrimary)
                Text(detail(step, reached: reached)).font(.footnote).foregroundColor(isNext ? AppColor.accent : AppColor.textSecondary)
            }
            Spacer(minLength: RVSpacing.s)
            RiderStepReward(step: step).opacity(reached || isNext ? 1 : 0.6)
        }
        .padding(.horizontal, RVSpacing.l)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ step: RiderStep, reached: Bool) -> String {
        if reached { return featureText("Geschafft", "Done") }
        guard let xp = step.xp else { return featureText("Noch gesperrt", "Still locked") }
        let left = max(0, xp - own.xp)
        return featureText("Noch \(left) XP", "\(left) XP to go")
    }

    private func marker(reached: Bool, isNext: Bool, isLast: Bool) -> some View {
        ZStack {
            if !isLast {
                Rectangle()
                    .fill(reached ? AppColor.accent : AppColor.separator)
                    .frame(width: 2, height: 56)
                    .offset(y: 28)
            }
            Image(systemName: symbol(reached: reached, isNext: isNext))
                .font(.title3)
                .foregroundColor(reached || isNext ? AppColor.accent : AppColor.textSecondary)
                .frame(width: 26, height: 26)
                .background(AppColor.surfaceElevated, in: Circle())
        }
        .frame(width: 26, height: 56)
        .accessibilityHidden(true)
    }

    private func symbol(reached: Bool, isNext: Bool) -> String {
        if reached { return "checkmark.circle.fill" }
        return isNext ? "circle.dashed" : "lock.circle.fill"
    }
}

/// Neue Farbe und/oder neuer Titel einer Station.
struct RiderStepReward: View {
    let step: RiderStep

    var body: some View {
        VStack(alignment: .trailing, spacing: RVSpacing.xs) {
            if let plate = step.plate {
                HStack(spacing: RVSpacing.s) {
                    Text(plate.title).font(.footnote).foregroundColor(AppColor.textPrimary)
                    RiderPlateBadge(plate: plate, level: step.level)
                }
            }
            if let title = step.title {
                Label(title.title, systemImage: "quote.bubble.fill").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            }
        }
        .lineLimit(1)
    }
}
