import SwiftUI
import CoreMotion

/// Sicherer Sturztest: echte Erkennung mit echten Bewegungsdaten, simulierte Fahrt (Geschwindigkeit vor dem Aufprall,
/// Stillstand danach). Kein Server, kein Countdown, kein Versand. Identisch zu Android `FallTestSession`.
struct FallTestSession {
    static let simulatedSpeed = 6.0
    static let maxDuration: TimeInterval = 90
    private var detector = RideRecognition()
    private let startedAt: TimeInterval
    private var lastFixAt: TimeInterval
    private(set) var alarmWouldTrigger = false
    private(set) var finishedAt: TimeInterval?

    init(startedAt: TimeInterval) {
        self.startedAt = startedAt
        self.lastFixAt = startedAt
        // Simulierte Fahrt: 6 m/s über 24 Sekunden vor Testbeginn (die Erkennung verlangt ≥ 20 s Fahrt vor einem Aufprall).
        for secondsBefore in stride(from: 24.0, through: 0, by: -2) {
            _ = detector.fix(at: startedAt - secondsBefore, speed: Self.simulatedSpeed, accuracy: 5, learnedAverage: Self.simulatedSpeed)
        }
    }

    mutating func motion(at: TimeInterval, g: Double, ux: Double, uy: Double, uz: Double) {
        guard finishedAt == nil else { return }
        detector.motion(at: at, g: g, ux: ux, uy: uy, uz: uz)
    }

    mutating func tick(at: TimeInterval) {
        guard finishedAt == nil else { return }
        if at - lastFixAt >= 2 {
            let impact = detector.diagnostics(at: at).impactDetected
            _ = detector.fix(at: at, speed: impact ? 0 : Self.simulatedSpeed, accuracy: 5, learnedAverage: Self.simulatedSpeed)
            lastFixAt = at
        }
        if detector.possibleFall(at: at) { alarmWouldTrigger = true; finishedAt = at }
        else if at - startedAt >= Self.maxDuration { finishedAt = at }
    }

    func diagnostics(at: TimeInterval) -> RideRecognition.Diagnostics { detector.diagnostics(at: at) }
    func elapsedSeconds(at: TimeInterval) -> Int { Int((finishedAt ?? at) - startedAt) }
}

/// Oberfläche des Sturztests (Fahrt-Bereich). Sensoren laufen nur während eines laufenden Tests.
struct FallTestCard: View {
    let rideActive: Bool
    @State private var session: FallTestSession?
    @State private var now = ProcessInfo.processInfo.systemUptime
    @State private var motion = CMMotionManager()
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        FeatureCard(title: featureText("Sturztest", "Fall test"), beta: true) {
            Text(featureText("Prüfe, wie die Sturzerkennung reagiert hätte. Lass das Handy z. B. auf ein Kissen fallen und lass es danach still liegen. Die Fahrt wird für den Test simuliert; Aufprall, Ruhe und Lage werden echt gemessen. Im Test wird nichts gesendet.",
                             "Check how fall detection would have reacted. Drop the phone onto a cushion, for example, and leave it still. The ride is simulated for the test; impact, stillness and orientation are measured for real. Nothing is sent during the test."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary)
            if rideActive {
                Text(featureText("Während einer aktiven Fahrt ist der Test nicht verfügbar.", "The test is unavailable during an active ride.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            } else if let current = session {
                let d = current.diagnostics(at: now)
                HStack(spacing: RVSpacing.xxl) {
                    metric(featureText("Aktuell", "Now"), String(format: "%.1f g", d.currentG))
                    metric(featureText("Spitze", "Peak"), String(format: "%.1f g", d.sessionPeakG))
                    metric(featureText("Zeit", "Time"), "\(current.elapsedSeconds(at: now)) s")
                }
                criterion(featureText("Fahrt vor dem Aufprall (simuliert)", "Ride before impact (simulated)"), true)
                criterion(featureText("Aufprall ≥ 3,5 g (oder ≥ 3 g nach freiem Fall)", "Impact ≥ 3.5 g (or ≥ 3 g after free fall)") + (d.impactDetected ? String(format: " · %.1f g", d.impactPeakG) : ""), d.impactDetected)
                criterion(featureText("Stillstand nach dem Aufprall", "Stop after impact"), d.stoppedAfterImpact)
                criterion(featureText("Ruhe ", "Stillness ") + String(format: "%.0f / %.0f s", min(d.stillSeconds, RideRecognition.stillSeconds), RideRecognition.stillSeconds), d.stillSeconds >= RideRecognition.stillSeconds)
                criterion(featureText("Lage geändert ≥ 30° oder Aufprall ≥ 6 g", "Orientation changed ≥ 30° or impact ≥ 6 g") + (d.orientationChangeDegrees.map { String(format: " · %.0f°", $0) } ?? ""),
                          (d.orientationChangeDegrees ?? 0) >= RideRecognition.orientationChangeDegrees || d.impactPeakG >= RideRecognition.hardImpactG)
                let finished = current.finishedAt != nil
                Text(current.alarmWouldTrigger
                     ? featureText("Ergebnis: Ein Sturzalarm wäre ausgelöst worden (30-Sekunden-Countdown). Im Test wurde nichts gesendet.", "Result: a fall alert would have been triggered (30-second countdown). Nothing was sent in the test.")
                     : (finished ? featureText("Ergebnis: Kein Sturzalarm.", "Result: no fall alert.") : featureText("Messung läuft …", "Measuring …")))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(current.alarmWouldTrigger ? AppColor.error : AppColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(RVSpacing.m)
                    .background(current.alarmWouldTrigger ? AppColor.error.opacity(0.14) : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                Button(finished ? featureText("Neuen Test starten", "Start new test") : featureText("Test beenden", "Stop test")) {
                    if finished { start() } else { stop() }
                }.buttonStyle(SafetyPrimaryStyle())
            } else {
                Button(featureText("Sturztest starten", "Start fall test")) { start() }.buttonStyle(SafetyPrimaryStyle())
            }
            Label(featureText("Der Test ersetzt keine echte Fahrt. Die Erkennung kann Stürze übersehen oder Fehlalarme auslösen.", "The test does not replace a real ride. Detection can miss falls or produce false alarms."), systemImage: "info.circle")
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
        .onReceive(timer) { _ in
            guard session != nil else { return }
            now = ProcessInfo.processInfo.systemUptime
            session?.tick(at: now)
            if session?.finishedAt != nil { motion.stopDeviceMotionUpdates(); motion.stopAccelerometerUpdates() }
        }
        .onDisappear { stop() }
    }

    private func start() {
        now = ProcessInfo.processInfo.systemUptime
        session = FallTestSession(startedAt: now)
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 0.02
            motion.startDeviceMotionUpdates(to: .main) { sample, _ in
                guard let sample else { return }
                let x = sample.userAcceleration.x + sample.gravity.x, y = sample.userAcceleration.y + sample.gravity.y, z = sample.userAcceleration.z + sample.gravity.z
                let m = sqrt(x * x + y * y + z * z)
                if m > 0 { session?.motion(at: sample.timestamp, g: m, ux: x / m, uy: y / m, uz: z / m) }
            }
        } else if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 0.02
            motion.startAccelerometerUpdates(to: .main) { sample, _ in
                guard let a = sample?.acceleration, let t = sample?.timestamp else { return }
                let m = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
                if m > 0 { session?.motion(at: t, g: m, ux: a.x / m, uy: a.y / m, uz: a.z / m) }
            }
        }
    }

    private func stop() {
        motion.stopDeviceMotionUpdates(); motion.stopAccelerometerUpdates()
        session = nil
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.bold()).foregroundColor(AppColor.textPrimary).monospacedDigit()
            Text(label).font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }

    private func criterion(_ text: String, _ met: Bool) -> some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: met ? "checkmark.circle.fill" : "circle").foregroundColor(met ? AppColor.accent : AppColor.textSecondary)
            Text(text).font(.footnote).foregroundColor(met ? AppColor.textPrimary : AppColor.textSecondary)
        }
    }
}

/// Sichtbarer Fahrtstatus (SOS-Startseite und Fahrt-Bereich), wie Android `RideStatusCard`.
struct RideStatusCard: View {
    @ObservedObject private var ride = RideSafetyMonitor.shared
    var body: some View {
        if ride.rideActive {
            VStack(alignment: .leading, spacing: RVSpacing.s + 2) {
                HStack(spacing: RVSpacing.m) {
                    Circle().fill(AppColor.accent).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("Fahrt aktiv", "Ride active")).font(.headline).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Sicherheitsfunktion läuft – auch im Hintergrund.", "Safety feature running – also in the background.")).font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    Spacer()
                    Button(featureText("Beenden", "Finish")) { Task { await ride.finish() } }.foregroundColor(AppColor.error)
                }
                if let check = ride.rideCheck { RideCheckPanel(check: check) }
            }
            .padding(RVSpacing.m + 2)
            .background(AppColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
    }
}
