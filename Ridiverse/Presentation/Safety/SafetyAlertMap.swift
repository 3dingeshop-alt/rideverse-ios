import SwiftUI
import MapKit
import CoreLocation

struct SafetyAlertMap:View {
    let latitude:Double
    let longitude:Double
    @State private var route:MKRoute?
    @StateObject private var location=CurrentLocationOnce()
    var body:some View {
        SafetyRouteMap(latitude:latitude,longitude:longitude,route:route).frame(height:260).clipShape(RoundedRectangle(cornerRadius:16))
            .task(id:"\(latitude),\(longitude)") {
                let status=CLLocationManager().authorizationStatus
                guard [.authorizedAlways,.authorizedWhenInUse].contains(status),let origin=await location.fetch() else{return}
                let request=MKDirections.Request()
                request.source=MKMapItem(placemark:MKPlacemark(coordinate:origin.coordinate))
                request.destination=MKMapItem(placemark:MKPlacemark(coordinate:CLLocationCoordinate2D(latitude:latitude,longitude:longitude)))
                request.transportType = .automobile
                route=try? await MKDirections(request:request).calculate().routes.first
            }
    }
}
private struct SafetyRouteMap:UIViewRepresentable {
    let latitude:Double;let longitude:Double;let route:MKRoute?
    func makeCoordinator()->Coordinator{Coordinator()}
    func makeUIView(context:Context)->MKMapView{let map=MKMapView();map.delegate=context.coordinator;return map}
    func updateUIView(_ map:MKMapView,context:Context){
        let target=CLLocationCoordinate2D(latitude:latitude,longitude:longitude)
        let marker=(map.annotations.first as? MKPointAnnotation) ?? MKPointAnnotation()
        if map.annotations.isEmpty{map.addAnnotation(marker);map.setRegion(MKCoordinateRegion(center:target,latitudinalMeters:1000,longitudinalMeters:1000),animated:false)}
        marker.coordinate=target;marker.title=featureText("Letzter gemeldeter Standort","Last reported location")
        if let route,context.coordinator.route !== route {
            map.removeOverlays(map.overlays);map.addOverlay(route.polyline)
            map.setVisibleMapRect(route.polyline.boundingMapRect,edgePadding:UIEdgeInsets(top:40,left:30,bottom:40,right:30),animated:true)
            context.coordinator.route=route
        }
    }
    final class Coordinator:NSObject,MKMapViewDelegate {
        var route:MKRoute?
        func mapView(_ mapView:MKMapView,rendererFor overlay:MKOverlay)->MKOverlayRenderer {
            let renderer=MKPolylineRenderer(overlay:overlay);renderer.strokeColor=UIColor(AppColor.accent);renderer.lineWidth=5;return renderer
        }
    }
}
