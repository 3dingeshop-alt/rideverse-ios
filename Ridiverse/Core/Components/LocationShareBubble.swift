import SwiftUI
import MapKit

/// Kleine, nicht interaktive Kartenvorschau für eine einzelne geteilte Position (MapKit, wie die
/// Freunde-Karte). Tippen öffnet die Standard-Kartenapp. Für Chat-Nachrichten (1:1 und Gruppen).
/// Spiegelt core/ui/components/LocationPreviewMap.kt (Android).
struct LocationShareBubble: View {
    let lat: Double
    let lng: Double
    let label: String

    private var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
    private var region: MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(coordinateRegion: .constant(region), interactionModes: [], annotationItems: [LocationPoint(coordinate: coordinate)]) { point in
                MapMarker(coordinate: point.coordinate, tint: .red)
            }
            .frame(height: 120)
            .allowsHitTesting(false)
            HStack(spacing: 6) {
                Image(systemName: "location.fill").foregroundColor(AppColor.accent)
                Text(label).font(.subheadline).foregroundColor(AppColor.textPrimary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: 240)
        .background(AppColor.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .onTapGesture { openInMaps() }
    }

    private struct LocationPoint: Identifiable {
        let id = UUID()
        let coordinate: CLLocationCoordinate2D
    }

    private func openInMaps() {
        let placemark = MKPlacemark(coordinate: coordinate)
        let item = MKMapItem(placemark: placemark)
        item.openInMaps()
    }
}
