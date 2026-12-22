import SwiftUI
import FirebaseFunctions

/// Ein Fehlercode als Karte: großer Code, Schwierigkeit als Farbe, Schritte zum Abhaken.
struct RepairEntryCard: View {
    let entry: RepairEntry
    @State var expanded: Bool
    /// Abgehakte Schritte, nur für diese Ansicht.
    @State private var done: Set<Int> = []

    init(entry: RepairEntry, expanded: Bool) {
        self.entry = entry
        _expanded = State(initialValue: expanded)
    }

    private var difficultyColor: Color {
        switch entry.difficulty {
        case .easy: return AppColor.success
        case .medium: return AppColor.warning
        case .hard: return AppColor.error
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            Button {
                withAnimation(RVMotion.settle) { expanded.toggle() }
            } label: { header }
            .buttonStyle(.plain)
            if expanded { details }
        }
        .padding(RVSpacing.m)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Text(entry.errorCode)
                .font(.headline.weight(.heavy).monospaced())
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundColor(AppColor.textPrimary)
                .padding(.horizontal, RVSpacing.xs)
                .frame(width: 60, height: 60)
                .background(difficultyColor.opacity(0.22), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(entry.title).font(.headline).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.leading)
                Text("\(entry.brand) \(entry.model)").font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                HStack(spacing: RVSpacing.s) {
                    pill(NSLocalizedString(entry.difficulty.germanLabel, comment: ""), color: difficultyColor)
                    if entry.communityVerified {
                        pill(NSLocalizedString("Community-geprüft", comment: ""), color: AppColor.success)
                    } else {
                        pill(NSLocalizedString("KI-generiert", comment: ""), color: AppColor.textSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundColor(AppColor.textSecondary)
        }
        .contentShape(Rectangle())
    }

    private func pill(_ title: String, color: Color) -> some View {
        Text(title).font(.caption2.weight(.bold)).foregroundColor(color).lineLimit(1)
            .padding(.horizontal, RVSpacing.s).padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
    }

    @ViewBuilder private var details: some View {
        if let imageUrl = entry.imageUrl, let url = URL(string: imageUrl), !imageUrl.isEmpty {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 160)
                .overlay {
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .contentShape(Rectangle())
        }
        if !entry.description.isEmpty {
            Text(featureText("Bedeutung und mögliche Ursachen", "Meaning and possible causes")).font(.subheadline.weight(.heavy))
            Text(entry.description).font(.subheadline).foregroundColor(AppColor.textPrimary)
        }
        if !entry.solutionSteps.isEmpty {
            Text(featureText("Nächste Schritte", "Next steps") + " · \(done.count)/\(entry.solutionSteps.count)")
                .font(.subheadline.weight(.heavy))
        }
        ForEach(Array(entry.solutionSteps.enumerated()), id: \.offset) { index, step in
            stepRow(index, step)
        }
        Text(featureText("KI kann Fehler machen. Fahrzeug und Modell mit der Quelle abgleichen. Bei Bremsen, Akku oder Hochspannung eine Fachwerkstatt hinzuziehen.", "AI can make mistakes. Check the vehicle and model against the source. For brakes, batteries or high voltage, consult a qualified workshop."))
            .font(.caption).foregroundColor(AppColor.textSecondary)
        if let sourceUrl = entry.sourceUrl, let url = URL(string: sourceUrl), sourceUrl.hasPrefix("https://") {
            Text(entry.checkedAtEpochMillis > 0 ? featureText("Stand: ", "As of: ") + Date(timeIntervalSince1970: Double(entry.checkedAtEpochMillis) / 1000).formatted(date: .abbreviated, time: .omitted) : featureText("Kein Prüfdatum hinterlegt.", "No review date recorded."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
            Link("Quelle öffnen", destination: url).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
        }
        RepairFeedbackControl(entry: entry).font(.footnote)
    }

    private func stepRow(_ index: Int, _ step: String) -> some View {
        let checked = done.contains(index)
        return Button {
            RVHaptic.light()
            if checked { done.remove(index) } else { done.insert(index) }
        } label: {
            HStack(alignment: .top, spacing: RVSpacing.m) {
                ZStack {
                    Circle().fill(checked ? AppColor.success : AppColor.pulse)
                    if checked { Image(systemName: "checkmark").font(.caption.weight(.heavy)) }
                    else { Text("\(index + 1)").font(.caption.bold()) }
                }
                .foregroundColor(AppColor.onBrand)
                .frame(width: 28, height: 28)
                Text(step).font(.subheadline)
                    .foregroundColor(checked ? AppColor.textSecondary : AppColor.textPrimary)
                    .strikethrough(checked)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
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
                // Sofort als gemeldet zeigen; bei einem Fehler zurücknehmen.
                busy=true;reported=true;message=nil
                Task { defer{busy=false};do {
                    _=try await Functions.functions(region:"europe-west3").httpsCallable("submitContentReport").call(["targetType":"repair","targetId":entry.id,"reason":"Bitte Zuordnung, Fehlercode und Beschreibung prüfen: \(entry.errorCode)"])
                    message=featureText("Der Admin prüft deinen Hinweis. Der Eintrag bleibt bis zur Entscheidung verfügbar.","The admin will review your report. The entry remains available until a decision.")
                }catch{reported=false;message=featureText(error.localizedDescription,"The report could not be submitted.")} }
            }.disabled(busy||reported||entry.id.isEmpty)
            if let message { Text(message).font(.caption).foregroundColor(AppColor.textSecondary) }
        }
    }
}
