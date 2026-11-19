import ActivityKit
import WidgetKit
import SwiftUI

@main struct RideStatusWidget:Widget {
    var body:some WidgetConfiguration {
        ActivityConfiguration(for:RideActivityAttributes.self){context in
            VStack(alignment:.leading){
                Text("RideVerse · Fahrt").font(.headline)
                HStack(alignment:.firstTextBaseline){
                    Text(context.isStale ? "—":context.state.speed).font(.largeTitle.bold().monospacedDigit())
                    Text("km/h").font(.subheadline)
                    Spacer()
                    Image(systemName:"lock.shield")
                }
                Text(context.isStale ? "RideVerse öffnen für aktuellen Fahrtstatus":context.state.status).font(.caption)
            }.padding().activityBackgroundTint(.black.opacity(0.85)).activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string:"rideverse://ride"))
        }dynamicIsland:{context in
            DynamicIsland{
                DynamicIslandExpandedRegion(.leading){Text("RideVerse")}
                DynamicIslandExpandedRegion(.trailing){Image(systemName:"lock.shield")}
                DynamicIslandExpandedRegion(.center){Text(context.isStale ? "— km/h":context.state.speed+" km/h").font(.title.bold().monospacedDigit())}
                DynamicIslandExpandedRegion(.bottom){Text(context.isStale ? "Fahrtstatus prüfen":context.state.status).font(.caption)}
            }compactLeading:{Image(systemName:"figure.outdoor.cycle")}
            compactTrailing:{Text(context.isStale ? "—":context.state.speed).monospacedDigit()}
            minimal:{Image(systemName:"figure.outdoor.cycle")}
                .widgetURL(URL(string:"rideverse://ride"))
        }
    }
}
