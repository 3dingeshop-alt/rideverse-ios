import SwiftUI
import MapKit

/// Markierung auf der RideVerse-Karte.
struct RVMapPin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let title: String
    var subtitle = ""
    /// SF-Symbol im Marker.
    var symbol = "mappin"
    var tint: UIColor = .systemOrange
    static func == (a: RVMapPin, b: RVMapPin) -> Bool {
        a.id == b.id && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude && a.subtitle == b.subtitle
    }
}

/// `MKMapView` für iOS 16: Markierungen, gefahrene Strecke, Schutzzone und eigener Standort.
struct RVMapView: UIViewRepresentable {
    var pins: [RVMapPin] = []
    var route: [CLLocationCoordinate2D] = []
    var zoneCenter: CLLocationCoordinate2D?
    var zoneRadius: Double = 0
    var showsUser = false
    /// Ändert sich dieser Wert, springt die Karte auf `center` (bzw. den eigenen Standort, wenn `center` fehlt).
    var recenterToken = 0
    var center: CLLocationCoordinate2D?
    /// Kartenmitte nach dem Verschieben – für das Festlegen der Schutzzone.
    var onCenterChange: ((CLLocationCoordinate2D) -> Void)?
    /// So weit verdeckt etwas den unteren Kartenrand; Apples Kartenzeichen rückt darüber.
    var bottomInset: CGFloat = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.pointOfInterestFilter = .excludingAll
        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.1, longitude: 10.4),
                                         span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let state = context.coordinator
        state.onCenterChange = onCenterChange
        map.showsUserLocation = showsUser
        map.layoutMargins = UIEdgeInsets(top: 8, left: 8, bottom: bottomInset, right: 8)
        if state.pins != pins {
            state.pins = pins
            map.removeAnnotations(map.annotations.filter { $0 is Pin })
            map.addAnnotations(pins.map(Pin.init))
        }
        let zoneKey = "\(zoneCenter?.latitude ?? 0),\(zoneCenter?.longitude ?? 0),\(zoneRadius),\(route.count)"
        if state.overlayKey != zoneKey {
            state.overlayKey = zoneKey
            map.removeOverlays(map.overlays)
            if let zoneCenter, zoneRadius > 0 { map.addOverlay(MKCircle(center: zoneCenter, radius: zoneRadius)) }
            if route.count > 1 {
                let line = MKPolyline(coordinates: route, count: route.count)
                map.addOverlay(line)
                map.setVisibleMapRect(line.boundingMapRect, edgePadding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30), animated: false)
            }
        }
        if state.recenterToken != recenterToken {
            state.recenterToken = recenterToken
            if let target = center ?? map.userLocation.location?.coordinate {
                map.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 700, longitudinalMeters: 700), animated: true)
            }
        }
    }

    final class Pin: NSObject, MKAnnotation {
        let pin: RVMapPin
        var coordinate: CLLocationCoordinate2D { pin.coordinate }
        var title: String? { pin.title }
        var subtitle: String? { pin.subtitle.isEmpty ? nil : pin.subtitle }
        init(_ pin: RVMapPin) { self.pin = pin }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var pins: [RVMapPin] = []
        var overlayKey = ""
        var recenterToken = 0
        var zoomed = false
        var onCenterChange: ((CLLocationCoordinate2D) -> Void)?

        /// Beim ersten Standort nah heranfahren (außer eine Strecke wird gezeigt).
        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard !zoomed, let here = userLocation.location?.coordinate, !mapView.overlays.contains(where: { $0 is MKPolyline }) else { return }
            zoomed = true
            mapView.setRegion(MKCoordinateRegion(center: here, latitudinalMeters: 700, longitudinalMeters: 700), animated: true)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? Pin else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "rv") as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "rv")
            view.annotation = annotation
            view.glyphImage = UIImage(systemName: pin.pin.symbol)
            view.markerTintColor = pin.pin.tint
            view.canShowCallout = true
            view.displayPriority = .required
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let line = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = UIColor(AppColor.accent)
                renderer.lineWidth = 4
                return renderer
            }
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                renderer.fillColor = UIColor(AppColor.accent).withAlphaComponent(0.18)
                renderer.strokeColor = UIColor(AppColor.accent)
                renderer.lineWidth = 2
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) { onCenterChange?(mapView.centerCoordinate) }
    }
}
