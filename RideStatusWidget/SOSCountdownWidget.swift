import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// SOS-Countdown auf dem Sperrbildschirm mit Abbrechen-Knopf (ab iOS 17; davor nur Anzeige, Abbrechen in der App).
struct SOSCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SOSActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                Text(context.state.isFall ? "Sturz erkannt – SOS" : "SOS wird gesendet").font(.headline)
                HStack(alignment: .firstTextBaseline) {
                    Text(timerInterval: Date()...max(Date(), context.state.endsAt), countsDown: true)
                        .font(.largeTitle.bold().monospacedDigit())
                    Spacer()
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                cancelButton
            }
            .padding().activityBackgroundTint(.black.opacity(0.85)).activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "rideverse://sos"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "exclamationmark.triangle.fill") }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), context.state.endsAt), countsDown: true)
                        .font(.title2.bold().monospacedDigit()).frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.bottom) { cancelButton }
            } compactLeading: {
                Image(systemName: "exclamationmark.triangle.fill")
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), context.state.endsAt), countsDown: true)
                    .monospacedDigit().frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .widgetURL(URL(string: "rideverse://sos"))
        }
    }

    @ViewBuilder private var cancelButton: some View {
        if #available(iOS 17.0, *) {
            Button(intent: SOSCancelIntent()) {
                Text("Mir geht’s gut – abbrechen").font(.subheadline.bold()).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(.green)
        } else {
            Text("Zum Abbrechen RideVerse öffnen").font(.caption)
        }
    }
}
