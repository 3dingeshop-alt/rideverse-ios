import SwiftUI

/// Lesende Live-Diagnose einer echten Fahrt (wie Android `RideCheck`): zeigt, ob die Sturzerkennung bei dieser Fahrt
/// überhaupt aktiv ist und welche Merkmale gerade erfüllt sind. Hat keinerlei Einfluss auf die Erkennung.
struct RideCheck {
    enum Reason { case noSensor, optInOff, globallyOff }
    let fallActive: Bool
    let reason: Reason?
    let speedKmh: Double?
    let accuracyMeters: Double?
    let travelReady: Bool
    let diagnostics: RideRecognition.Diagnostics
}

struct RideCheckPanel: View {
    let check: RideCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !check.fallActive {
                HStack(alignment: .top, spacing: RVSpacing.s) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.footnote).foregroundColor(AppColor.warning)
                    Text(reasonText).font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                }
            } else {
                let d = check.diagnostics
                Text(featureText("Sturzerkennung aktiv – Live-Prüfung", "Fall detection active – live check")).font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                // Verdacht = Aufprall während der Fahrt, der gerade geprüft wird. Ohne Verdacht erscheinen keine Merkmale,
                // damit eine normale Fahrt nicht wie ein halber Alarm aussieht. Identisch zu Android `RideCheckPanel`.
                let candidate = d.impactDetected && !d.alreadyReported
                line(featureText("Fahrt erkannt (GPS ", "Ride detected (GPS ") + gpsText + ")", check.travelReady || candidate)
                if !candidate {
                    Text(featureText("Alles unauffällig – die Fahrt wird überwacht.", "All clear – the ride is being monitored.") + " " + featureText("Spitze bisher ", "peak so far ") + String(format: "%.1f g", d.sessionPeakG)).font(.caption).foregroundColor(AppColor.textSecondary)
                } else {
                    Text(featureText("Möglicher Sturz wird geprüft …", "Checking a possible fall …")).font(.caption.weight(.semibold)).foregroundColor(AppColor.warning)
                    line(featureText("Aufprall", "Impact") + String(format: " · %.1f g", d.impactPeakG), true)
                    line(featureText("Stillstand nach dem Aufprall", "Stop after impact"), d.stoppedAfterImpact)
                    line(featureText("Ruhe ", "Stillness ") + String(format: "%.0f / %d s", min(d.stillSeconds, RideRecognition.stillSeconds), Int(RideRecognition.stillSeconds)), d.stillSeconds >= RideRecognition.stillSeconds)
                    line(featureText("Lage ≥ 30° oder Aufprall ≥ 6 g", "Orientation ≥ 30° or impact ≥ 6 g") + (d.orientationChangeDegrees.map { String(format: " · %.0f°", $0) } ?? ""),
                         (d.orientationChangeDegrees ?? 0) >= RideRecognition.orientationChangeDegrees || d.impactPeakG >= RideRecognition.hardImpactG)
                }
                if d.alreadyReported { Text(featureText("Letzter Sturz wurde erkannt und gemeldet.", "Last fall was detected and reported.")).font(.caption).foregroundColor(AppColor.accent) }
            }
        }
    }

    private var reasonText: String {
        switch check.reason {
        case .noSensor: return featureText("Sturzerkennung bei dieser Fahrt aus: kein Bewegungssensor.", "Fall detection off for this ride: no motion sensor.")
        case .optInOff: return featureText("Sturzerkennung bei dieser Fahrt aus: Schalter „Sturzerkennung erlauben“ ist aus.", "Fall detection off for this ride: “Allow fall detection” is off.")
        default: return featureText("Sturzerkennung bei dieser Fahrt aus: Die automatische Erkennung ist in der SOS-Verwaltung noch nicht freigeschaltet.", "Fall detection off for this ride: automatic detection is not yet enabled in SOS administration.")
        }
    }

    private var gpsText: String {
        let speed = check.speedKmh.map { String(format: "%.0f km/h", $0) } ?? featureText("keine Geschwindigkeit", "no speed")
        return speed + (check.accuracyMeters.map { String(format: " · ±%.0f m", $0) } ?? "")
    }

    private func line(_ text: String, _ met: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: met ? "checkmark.circle.fill" : "circle").font(.caption).foregroundColor(met ? AppColor.accent : AppColor.textSecondary)
            Text(text).font(.caption).foregroundColor(met ? AppColor.textPrimary : AppColor.textSecondary)
        }
    }
}
