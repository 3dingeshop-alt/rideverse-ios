import SwiftUI
import MapKit

/// „Wo steht mein Fahrzeug“: Standort mit einem Tipp merken, zu Fuß zurückfinden, wieder löschen. Alles bleibt auf dem Gerät.
struct ParkingView: View {
    /// true beim Start über die Schnellaktion: sofort den jetzigen Standort merken.
    var saveOnAppear = false
    @StateObject private var location = CurrentLocationOnce()
    @State private var spot = ParkingStore.load()
    @State private var busy = false
    @State private var failed = false
    @State private var savedOnAppear = false
    @State private var recenter = 1
    @State private var confirmReplace = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.m) {
                if let spot { saved(spot) } else { empty }
                if busy { ProgressView(featureText("Standort wird bestimmt …", "Getting your location …")).tint(AppColor.accent) }
                if failed {
                    Text(featureText("Kein Standort. Prüfe, ob RideVerse ihn verwenden darf, und versuche es draußen noch einmal.",
                                     "No location. Check that RideVerse may use it and try again outdoors."))
                        .font(.footnote).foregroundColor(AppColor.warning).multilineTextAlignment(.center)
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link(featureText("Einstellungen öffnen", "Open settings"), destination: url).font(.subheadline.weight(.semibold))
                    }
                }
                Text(featureText("Der Parkplatz wird nur auf diesem Gerät gespeichert.", "The parking spot is stored on this device only."))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.l)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Wo steht mein Fahrzeug", "Where is my vehicle"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard saveOnAppear, !savedOnAppear else { return }
            savedOnAppear = true
            await save()
        }
        .confirmationDialog(featureText("Gemerkten Parkplatz ersetzen?", "Replace the saved spot?"), isPresented: $confirmReplace, titleVisibility: .visible) {
            Button(featureText("Durch jetzigen Standort ersetzen", "Replace with current location")) { Task { await save() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(featureText("Parkplatz löschen?", "Delete parking spot?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(featureText("Löschen", "Delete"), role: .destructive) { ParkingStore.delete(); spot = nil }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
    }

    private var empty: some View {
        VStack(spacing: RVSpacing.m) {
            RVIconTile(icon: "parkingsign", tint: AppColor.accent, size: 64)
            Text(featureText("Noch nichts gemerkt", "Nothing saved yet")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Stell dich neben dein Fahrzeug und tippe auf den Knopf.", "Stand next to your vehicle and tap the button."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            Button(featureText("Parkplatz hier merken", "Save spot here")) { Task { await save() } }
                .buttonStyle(SafetyPrimaryStyle()).disabled(busy)
        }
        .padding(.top, RVSpacing.xxl)
    }

    private func saved(_ spot: ParkingSpot) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
        return VStack(spacing: RVSpacing.m) {
            RVMapView(pins: [RVMapPin(id: "parking", coordinate: coordinate, title: featureText("Mein Fahrzeug", "My vehicle"), symbol: "parkingsign")],
                      recenterToken: recenter, center: coordinate)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            VStack(spacing: 2) {
                Text(featureText("Gemerkt am ", "Saved ") + spot.savedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline).foregroundColor(AppColor.textPrimary)
                Text(featureText("Genauigkeit etwa \(Int(spot.accuracy.rounded())) m", "Accuracy about \(Int(spot.accuracy.rounded())) m"))
                    .font(.footnote).foregroundColor(spot.accuracy > 50 ? AppColor.warning : AppColor.textSecondary)
            }
            Button {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                item.name = featureText("Mein Fahrzeug", "My vehicle")
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            } label: {
                Label(featureText("Route zurück (zu Fuß)", "Walk back to it"), systemImage: "figure.walk")
            }
            .buttonStyle(SafetyPrimaryStyle())
            HStack {
                Button(featureText("Neu merken", "Save again")) { confirmReplace = true }.disabled(busy)
                Spacer()
                Button(featureText("Löschen", "Delete"), role: .destructive) { confirmDelete = true }
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    @MainActor private func save() async {
        guard !busy else { return }
        busy = true; failed = false
        defer { busy = false }
        guard let value = await location.fetch(), value.horizontalAccuracy >= 0 else { failed = true; return }
        let new = ParkingSpot(latitude: value.coordinate.latitude, longitude: value.coordinate.longitude, accuracy: value.horizontalAccuracy, savedAt: Date())
        ParkingStore.save(new)
        spot = new
        recenter += 1
        RVHaptic.light()
    }
}
