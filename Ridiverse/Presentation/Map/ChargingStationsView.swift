import SwiftUI
import MapKit

/// Ladesäulen nach Entfernung: die nächste groß mit Route-Knopf, darunter die kompakte Liste.
struct ChargingStationsView: View {
    @ObservedObject var vm: ChargingStationsModel

    var body: some View {
        VStack(spacing: RVSpacing.m) {
            if !vm.availableConnectors.isEmpty { connectorChips }
            if vm.busy {
                VStack(spacing: RVSpacing.m) {
                    ProgressView().tint(AppColor.accent)
                    Text(featureText("Suche Ladesäulen in deiner Nähe …", "Finding chargers near you …"))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                .padding(RVSpacing.xxxl)
            } else if let failure = vm.failure {
                notice(failure)
            } else if vm.searched && vm.stations.isEmpty {
                notice(featureText("Keine Ladesäulen in deiner Nähe gefunden.", "No chargers found nearby."))
            }
            if !vm.stations.isEmpty {
                if let hint = vm.hint { StationHint(text: hint) }
                results
            }
        }
    }

    private func notice(_ text: String) -> some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: "bolt.car").font(.largeTitle).foregroundColor(AppColor.textSecondary)
            Text(text).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            Button(featureText("Erneut suchen", "Search again")) { vm.load() }.foregroundColor(AppColor.accent)
        }
        .padding(RVSpacing.xl)
    }

    private var connectorChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                RidiverseChip(title: featureText("Alle", "All"), isSelected: vm.connector == nil, onDark: false, large: true) { vm.connector = nil }
                ForEach(vm.availableConnectors, id: \.self) { key in
                    RidiverseChip(title: label(key), isSelected: vm.connector == key, onDark: false, large: true) { vm.connector = key }
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    @ViewBuilder private var results: some View {
        let list = vm.visible
        if let nearest = list.first {
            hero(nearest)
            if list.count > 1 {
                RVSectionHeader(title: featureText("Weitere in der Nähe", "More nearby"))
                RVGroup {
                    ForEach(Array(list.dropFirst().enumerated()), id: \.element.id) { index, station in
                        if index > 0 { RVDivider(inset: RVSpacing.l) }
                        Button { open(station) } label: { row(station) }.buttonStyle(RVPressStyle(scale: 0.98))
                    }
                }
            }
        }
        VStack(spacing: RVSpacing.s) {
            Text(vm.attribution)
            Text(featureText("Preise nur, wenn die Datenquelle sie nennt – ohne Gewähr. Ob eine Säule frei ist, zeigen wir nicht. Stecker und Leistung sind nicht überall eingetragen.",
                             "Prices only if the data source states them – no guarantee. We do not show whether a charger is free to use right now. Plugs and power are not listed everywhere."))
        }
        .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
        .padding(.horizontal, RVSpacing.l)
    }

    private func hero(_ station: ChargingStation) -> some View {
        VStack(spacing: RVSpacing.m) {
            RVBadge(text: featureText("Am nächsten", "Closest"))
            VStack(spacing: RVSpacing.xs) {
                Text(station.name).font(.title3.weight(.heavy)).multilineTextAlignment(.center).lineLimit(2)
                if !station.operatorName.isEmpty && station.operatorName != station.name {
                    Text(station.operatorName).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                if !station.address.isEmpty {
                    Text(station.address).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Text(summary(station)).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).multilineTextAlignment(.center)
                if let price = priceText(station) {
                    Text(price).font(.footnote).foregroundColor(AppColor.success).multilineTextAlignment(.center)
                }
            }
            Button { open(station) } label: {
                Label(featureText("Route starten", "Start route"), systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
            .buttonStyle(RVPressStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(AppColor.pulse.opacity(0.5), lineWidth: 1).allowsHitTesting(false))
        .padding(.horizontal, RVSpacing.l)
    }

    private func row(_ station: ChargingStation) -> some View {
        HStack(spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(station.name).font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                let place = [station.operatorName == station.name ? "" : station.operatorName, station.address].filter { !$0.isEmpty }.joined(separator: " · ")
                if !place.isEmpty {
                    Text(place).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Text(summary(station)).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(2)
                if let price = priceText(station) {
                    Text(price).font(.caption).foregroundColor(AppColor.success).lineLimit(2)
                }
            }
            Spacer(minLength: RVSpacing.s)
            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").foregroundColor(AppColor.accent)
                .accessibilityLabel(featureText("Route starten", "Start route"))
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m).contentShape(Rectangle())
    }

    /// „0.4 km · Schuko, Typ 2 · bis 22 kW“. Mit gewähltem Stecker zählt nur dessen Leistung.
    private func summary(_ station: ChargingStation) -> String {
        var parts = [String(format: "%.1f km", locale: rvLocale, station.distance / 1000)]
        if !station.connectors.isEmpty { parts.append(station.connectors.map { label($0) }.joined(separator: ", ")) }
        let power: Double?
        if let key = vm.connector { power = station.outputs[key] } else { power = station.powerKw }
        if let power { parts.append(featureText("bis", "up to") + String(format: " %g kW", power)) }
        return parts.joined(separator: " · ")
    }

    private func priceText(_ station: ChargingStation) -> String? {
        if station.isFree { return featureText("Laut Quelle kostenlos", "Free according to the source") }
        if station.priceNote.isEmpty { return nil }
        return featureText("Preis laut Quelle: ", "Price according to source: ") + station.priceNote
    }

    private func label(_ connector: String) -> String {
        connector == "Type 2" ? featureText("Typ 2", "Type 2") : connector
    }

    private func open(_ station: ChargingStation) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: station.coordinate))
        item.name = station.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
