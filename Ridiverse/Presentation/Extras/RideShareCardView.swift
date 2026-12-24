import SwiftUI
import CoreLocation

/// Fahrt-Rückblick als Bild zum Teilen: Kilometer, Fahrzeit und auf Wunsch die Streckenform. Bewusst ohne Tempo.
struct RideShareCardView: View {
    let ride: RideRecord
    @State private var showShape = true
    @State private var image: UIImage?

    @MainActor private var segments: [[CLLocationCoordinate2D]] {
        RideShareRoute.visibleSegments(ride.route, zoneCenter: LiveShare.shared.zone, zoneRadius: LiveShare.shared.zoneRadius)
    }

    var body: some View {
        ShareCardPreview(image: image) {
            if segments.isEmpty {
                note(featureText("Ohne Streckenform: Für diese Fahrt gibt es keine Strecke, die weit genug von Start, Ziel und privater Zone entfernt ist.",
                                 "No route shape: nothing of this ride is far enough from start, finish and your private zone."))
            } else {
                Toggle(featureText("Streckenform zeigen", "Show route shape"), isOn: $showShape)
                    .font(.subheadline).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
                note(featureText("Je 300 m um Start und Ziel und deine private Zone werden nicht gezeichnet. Keine Karte, kein Tempo.",
                                 "300 m around start and finish and your private zone are never drawn. No map, no speed."))
            }
        }
        .navigationTitle(featureText("Fahrt-Rückblick", "Ride recap"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: showShape) {
            image = ShareCard.render(RideCard(ride: ride, segments: showShape ? segments : []))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RideCard: View {
    let ride: RideRecord
    let segments: [[CLLocationCoordinate2D]]

    private var duration: String {
        let minutes = max(1, Int((ride.durationSeconds / 60).rounded()))
        return minutes < 60 ? "\(minutes) min" : String(format: "%d h %02d min", minutes / 60, minutes % 60)
    }

    var body: some View {
        ShareCardFrame(detail: ShareCard.date(ride.startedAt)) {
            if segments.isEmpty {
                Spacer()
            } else {
                RouteShape(segments: segments)
                    .stroke(AppColor.pulse, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .padding(.vertical, RVSpacing.xxl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(ShareCard.decimal(ride.distanceMeters / 1000))
                .font(ShareCardType.hero).foregroundColor(AppColor.onMedia).lineLimit(1).minimumScaleFactor(0.5)
            Text(featureText("KILOMETER", "KILOMETRES")).font(ShareCardType.unit).foregroundColor(AppColor.onMediaMuted)
            ShareCardRow(label: featureText("Fahrzeit", "Riding time"), value: duration)
            if segments.isEmpty { Spacer() }
        }
    }
}

/// Zeichnet die Abschnitte maßstabsgetreu und mittig; Norden ist oben.
private struct RouteShape: Shape {
    let segments: [[CLLocationCoordinate2D]]

    func path(in rect: CGRect) -> Path {
        let all = segments.flatMap { $0 }
        guard let first = all.first else { return Path() }
        let shrink = cos(first.latitude * .pi / 180)
        func flat(_ c: CLLocationCoordinate2D) -> CGPoint { CGPoint(x: c.longitude * shrink, y: -c.latitude) }
        let points = all.map(flat)
        let minX = points.map(\.x).min() ?? 0, maxX = points.map(\.x).max() ?? 0
        let minY = points.map(\.y).min() ?? 0, maxY = points.map(\.y).max() ?? 0
        let scale = min(rect.width / max(maxX - minX, 0.000001), rect.height / max(maxY - minY, 0.000001))
        let dx = rect.midX - (minX + maxX) / 2 * scale
        let dy = rect.midY - (minY + maxY) / 2 * scale
        var path = Path()
        for segment in segments {
            let line = segment.map { c -> CGPoint in
                let p = flat(c)
                return CGPoint(x: p.x * scale + dx, y: p.y * scale + dy)
            }
            path.addLines(line)
        }
        return path
    }
}
