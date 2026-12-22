import SwiftUI

/// Ein Fahrzeug bewusst im Profil zeigen. Standard ist privat; hier steht genau, was andere sehen.
struct VehicleSharingSheet: View {
    let vehicle: ScooterProfile
    @ObservedObject private var store = RiderStore.shared
    @Environment(\.dismiss) private var dismiss

    private var isPublic: Bool { store.isPublic(vehicle.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    Toggle(isOn: Binding(get: { isPublic }, set: { store.setPublic($0, vehicleId: vehicle.id) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(featureText("Im Profil zeigen", "Show on profile")).font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            Text(status).font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                    }
                    .tint(AppColor.pulse)
                    .disabled(store.savingVehicle != nil)
                    .rvCard()
                    line("eye", featureText("Sichtbar: Foto, Name, Marke und Modell", "Visible: photo, name, brand and model"))
                    line("eye.slash", featureText("Nie sichtbar: Standort, Fahrten, Notizen und Pflege", "Never visible: location, rides, notes and maintenance"))
                    line("rectangle.and.text.magnifyingglass", featureText("Achte darauf, dass auf dem Foto kein Kennzeichen zu lesen ist.", "Make sure no license plate is readable in the photo."))
                }
                .padding(RVSpacing.xl)
            }
            .navigationTitle(vehicle.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
            .toast($store.message)
        }
        .rideverseAppearance()
        .presentationDetents([.medium, .large])
        .rvGlassSheet()
    }

    private var status: String {
        if store.savingVehicle == vehicle.id { return featureText("Wird gespeichert …", "Saving …") }
        return isPublic ? featureText("Öffentlich", "Public") : featureText("Privat, nur du siehst es", "Private, only you can see it")
    }

    private func line(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Image(systemName: icon).font(.body).foregroundColor(AppColor.accent).frame(width: RVSpacing.xxl)
            Text(text).font(.subheadline).foregroundColor(AppColor.textPrimary)
        }
    }
}
