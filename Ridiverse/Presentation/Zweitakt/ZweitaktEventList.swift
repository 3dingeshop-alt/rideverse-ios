import SwiftUI

/// Terminliste des Zweitaktkalenders mit allen Zuständen: keine Region, Laden, Fehler, nichts gefunden, Termine nach Zeitraum gruppiert.
struct ZweitaktEventList: View {
    @ObservedObject var store: ZweitaktStore
    let placeName: String
    @ObservedObject private var favorites = ZweitaktFavorites.shared

    var body: some View {
        if store.center == nil {
            ZweitaktEmptyState(icon: "location.circle",
                               text: featureText("Wähle deine Region oder erlaube den Standort. Dann zeigen wir dir Termine im Umkreis von \(store.radiusKm) km.",
                                                 "Choose your region or allow your location. We will then show events within \(store.radiusKm) km."))
        } else if !store.hasSnapshot {
            if store.refreshFailed && !store.isLoading { loadFailed } else { loading }
        } else {
            let list = store.visibleEvents
            if list.isEmpty { emptyState } else { results(list) }
        }
    }

    private var loading: some View {
        ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxxl)
    }

    /// Der Hinweis auf die Störung selbst steht schon darüber (`statusHeader`).
    private var loadFailed: some View {
        ZweitaktEmptyState(icon: "arrow.clockwise.circle",
                           text: featureText("Es sind noch keine Termine auf deinem iPhone gespeichert.", "No events are saved on your iPhone yet."),
                           actions: [ZweitaktEmptyState.Action(title: featureText("Erneut versuchen", "Try again")) { Task { await store.refresh(manual: true) } }])
    }

    // MARK: Termine

    private func results(_ list: [ZweitaktEvent]) -> some View {
        let hidden = list.count - store.limit
        return LazyVStack(alignment: .leading, spacing: RVSpacing.l) {
            ForEach(ZweitaktSection.group(Array(list.prefix(store.limit)))) { section in
                sectionHeader(section)
                ForEach(section.events) { event in
                    NavigationLink(value: event) { ZweitaktEventRow(event: event, distanceKm: store.distanceKm(event)) }
                        .buttonStyle(RVPressStyle(scale: 0.98))
                }
            }
            if hidden > 0 {
                // Beim Herunterscrollen kommt die nächste Portion von selbst. Die neue Kennung löst `onAppear` jedes Mal wieder aus.
                ProgressView().tint(AppColor.accent)
                    .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.l)
                    .id("more-\(store.limit)")
                    .onAppear { store.showMore() }
                    .accessibilityLabel(featureText("Weitere Termine werden geladen", "Loading more events"))
            }
        }
    }

    private func sectionHeader(_ section: ZweitaktSection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(section.title).font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary)
            if let subtitle = section.subtitle {
                Text(subtitle).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(.top, RVSpacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Nichts gefunden

    @ViewBuilder private var emptyState: some View {
        if store.isSearching {
            ZweitaktEmptyState(icon: "magnifyingglass",
                               text: featureText("Kein Treffen zu dieser Suche gefunden.", "No event found for this search."),
                               actions: resetActions)
        } else if store.onlyFavorites {
            ZweitaktEmptyState(icon: "star", text: noFavoritesText,
                               actions: [ZweitaktEmptyState.Action(title: featureText("Alle Termine zeigen", "Show all events")) { store.onlyFavorites = false }] + resetActions)
        } else {
            ZweitaktEmptyState(icon: "calendar", text: noEventsText, actions: widenActions + resetActions)
        }
    }

    private var noFavoritesText: String {
        favorites.ids.isEmpty
            ? featureText("Noch kein Termin mit Stern gemerkt.", "No saved events yet.")
            : featureText("Keiner deiner gemerkten Termine passt zu dieser Auswahl.", "None of your saved events match this selection.")
    }

    private var noEventsText: String {
        if store.center?.isAll == true {
            return store.hasFilters
                ? featureText("Keine Termine zu dieser Auswahl.", "No events match this selection.")
                : featureText("Aktuell sind keine Termine eingetragen. Schau später wieder vorbei.", "No events are listed right now. Check back later.")
        }
        return store.hasFilters
            ? featureText("Zu dieser Auswahl gibt es kein Treffen im Umkreis von \(store.radiusKm) km um \(placeName).",
                          "No event matches this selection within \(store.radiusKm) km of \(placeName).")
            : featureText("Gerade gibt es kein Treffen im Umkreis von \(store.radiusKm) km um \(placeName).",
                          "There are no events within \(store.radiusKm) km of \(placeName) right now.")
    }

    /// „Umkreis erweitern“ springt gleich zur nächsten Stufe, in der es wirklich ein Treffen gibt.
    private var widenActions: [ZweitaktEmptyState.Action] {
        guard let target = store.widening else { return [] }
        let area: String
        switch target {
        case .radius(let km): area = "\(km) km"
        case .all: area = featureText("ganz Deutschland", "all of Germany")
        }
        return [ZweitaktEmptyState.Action(title: featureText("Umkreis erweitern (\(area))", "Widen the area (\(area))")) { store.widen(to: target) }]
    }

    private var resetActions: [ZweitaktEmptyState.Action] {
        guard store.hasFilters else { return [] }
        return [ZweitaktEmptyState.Action(title: featureText("Filter zurücksetzen", "Clear filters")) { store.resetFilters() }]
    }
}

/// Ruhiger Leerzustand: Symbol, ein Satz und höchstens wenige Knöpfe (der erste ist der wichtigste).
struct ZweitaktEmptyState: View {
    struct Action {
        let title: String
        let perform: () -> Void

        init(title: String, perform: @escaping () -> Void) {
            self.title = title
            self.perform = perform
        }
    }

    let icon: String
    let text: String
    var actions: [Action] = []

    var body: some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: icon).font(.largeTitle).foregroundColor(AppColor.accent).accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            ForEach(actions.indices, id: \.self) { index in button(actions[index], primary: index == 0) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
    }

    private func button(_ action: Action, primary: Bool) -> some View {
        Button(action: action.perform) {
            Text(action.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .foregroundColor(primary ? AppColor.onBrand : AppColor.accent)
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                .background(primary ? AppColor.pulse : AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
    }
}
