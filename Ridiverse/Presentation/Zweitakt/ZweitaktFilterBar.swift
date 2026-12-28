import SwiftUI
import UIKit

/// Filter der Terminliste in zwei Reihen: oben Region, Umkreis, Art und Gemerkte, darunter der Zeitraum (immer sichtbar).
struct ZweitaktFilterBar: View {
    @ObservedObject var store: ZweitaktStore
    @ObservedObject private var favorites = ZweitaktFavorites.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            scrollRow {
                regionMenu
                radiusMenu
                savedChip
                typeChips
            }
            if store.center != nil { scrollRow { periodChips } }
        }
        .alert(featureText("Standort nicht verfügbar", "Location unavailable"), isPresented: locationAlert) {
            Button(featureText("Einstellungen", "Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(featureText("Erlaube RideVerse den Standort in den iPhone-Einstellungen oder wähle dein Bundesland aus.",
                             "Allow location access for RideVerse in the iPhone settings or choose your state."))
        }
    }

    private var locationAlert: Binding<Bool> {
        Binding(get: { store.locationFailed }, set: { if !$0 { store.locationFailed = false } })
    }

    private func scrollRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) { content() }
        }
    }

    // MARK: Region und Umkreis

    private var regionMenu: some View {
        Menu {
            Button(featureText("Mein Standort", "My location")) { store.useMyLocation() }
            Button(featureText("Alle (ganz Deutschland)", "All (all of Germany)")) { store.chooseAll() }
            ForEach(ZweitaktGeo.regions, id: \.self) { region in
                Button(region) { store.chooseRegion(region) }
            }
        } label: {
            ZweitaktChipLabel(title: regionTitle, selected: store.center == nil, showsMenu: true)
        }
    }

    @ViewBuilder private var radiusMenu: some View {
        if let center = store.center, !center.isAll {
            Menu {
                ForEach(ZweitaktGeo.radiusOptions, id: \.self) { km in
                    Button("\(km) km") { store.radiusKm = km }
                }
            } label: {
                ZweitaktChipLabel(title: featureText("Umkreis \(store.radiusKm) km", "Radius \(store.radiusKm) km"), selected: false, showsMenu: true)
            }
        }
    }

    private var regionTitle: String {
        guard let center = store.center else { return featureText("Region wählen", "Choose region") }
        if center.isAll { return featureText("Ganz Deutschland", "All of Germany") }
        return center.regionName ?? featureText("Mein Standort", "My location")
    }

    // MARK: Chips

    @ViewBuilder private var savedChip: some View {
        if !favorites.ids.isEmpty || store.onlyFavorites {
            chip(featureText("★ Gemerkt", "★ Saved"), selected: store.onlyFavorites) { store.onlyFavorites.toggle() }
        }
    }

    @ViewBuilder private var typeChips: some View {
        if store.availableTypes.count > 1 || store.filter != nil {
            chip(featureText("Alle Arten", "All types"), selected: store.filter == nil) { store.filter = nil }
            ForEach(store.availableTypes, id: \.self) { type in
                chip(ZweitaktStore.title(for: type), selected: store.filter == type) { store.filter = type }
            }
        }
    }

    private var periodChips: some View {
        Group {
            chip(featureText("Alle Termine", "All dates"), selected: store.period == nil) { store.period = nil }
            ForEach(ZweitaktPeriod.allCases, id: \.self) { period in
                chip(period.title, selected: store.period == period) { store.period = period }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { ZweitaktChipLabel(title: title, selected: selected) }
            .buttonStyle(RVPressStyle(scale: 0.95))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Einheitliche Pille für Filter; mit Pfeil, wenn sie ein Menü öffnet.
struct ZweitaktChipLabel: View {
    let title: String
    let selected: Bool
    var showsMenu = false

    var body: some View {
        HStack(spacing: RVSpacing.xs) {
            Text(title).lineLimit(1)
            if showsMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
        }
        .font(.footnote.weight(.semibold))
        .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
        .background(selected ? AppColor.pulse : AppColor.surfaceElevated, in: Capsule())
    }
}
