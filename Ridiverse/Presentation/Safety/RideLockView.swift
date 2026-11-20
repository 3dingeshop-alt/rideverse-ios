import SwiftUI

@MainActor final class RideTouchLock:ObservableObject {
    static let shared=RideTouchLock()
    @Published var enabled=UserDefaults.standard.object(forKey:"ride-rain-lock") as? Bool ?? true {
        didSet{UserDefaults.standard.set(enabled,forKey:"ride-rain-lock");relock()}
    }
    @Published private(set) var unlocked=false
    private var expiry:Task<Void,Never>?
    func relock(){expiry?.cancel();expiry=nil;unlocked=false}
    func unlock(){expiry?.cancel();unlocked=true;expiry=Task{try? await Task.sleep(nanoseconds:15_000_000_000);if !Task.isCancelled{unlocked=false}}}
}

struct RideLockView:View {
    let openSafety:()->Void
    @ObservedObject private var ride=RideSafetyMonitor.shared
    @State private var start:TimeInterval?
    @State private var progress=0.0
    @State private var confirm=false
    var body:some View {
        ScrollView{VStack(spacing:RVSpacing.l){
            Text(featureText("Fahrt · Regensperre","Ride · rain lock")).font(.title2.bold())
            Text((ride.rideCheck?.speedKmh).map{String(format:"%.0f",$0)} ?? "—").font(.largeTitle.bold().monospacedDigit())
            Text("km/h").font(.headline)
            Text(ride.status).foregroundColor(AppColor.textSecondary)
            Text(featureText("Andere Bereiche sind gegen versehentliche Berührungen gesperrt. Zum Bedienen 3 Sekunden halten und loslassen.","Other sections are protected from accidental touches. Hold for 3 seconds, then release to use the app.")).font(.subheadline)
            VStack(spacing:RVSpacing.m){
                Text(featureText("3 Sekunden halten · 15 Sekunden entsperren","Hold 3 seconds · unlock for 15 seconds")).font(.headline)
                ProgressView(value:progress)
            }.padding(RVSpacing.l).background(AppColor.surface,in:RoundedRectangle(cornerRadius:RVRadius.l))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{value in
                    if abs(value.translation.width)>RVSpacing.xl || abs(value.translation.height)>RVSpacing.xl {start=nil;progress=0;return}
                    if start==nil{start=ProcessInfo.processInfo.systemUptime}
                }.onEnded{_ in
                    let intentional=start.map{ProcessInfo.processInfo.systemUptime-$0>=3} ?? false
                    start=nil;progress=0;if intentional{openSafety()}
                })
                .accessibilityAddTraits(.isButton).accessibilityAction{confirm=true}
            SosHoldButton(enabled:true,onTrigger:{
                if LocalRideSettings.manualReady{Task{await ride.begin(mode:.alert)}}else{openSafety()}
            },onTapToConfirm:{ /* Isolated rain taps never open an SOS confirmation. */ })
        }.padding(RVSpacing.xl).frame(maxWidth:.infinity)}
            .frame(maxWidth:.infinity,maxHeight:.infinity).background(AppColor.background).foregroundColor(AppColor.textPrimary)
            .task{while !Task.isCancelled{if let start{progress=min(1,(ProcessInfo.processInfo.systemUptime-start)/3)};try? await Task.sleep(nanoseconds:50_000_000)}}
            .alert(featureText("Regensperre kurz lösen?","Temporarily unlock?"),isPresented:$confirm){
                Button(featureText("Entsperren","Unlock"),action:openSafety)
                Button(featureText("Abbrechen","Cancel"),role:.cancel){}
            }message:{Text(featureText("Nach 15 Sekunden wird wieder gesperrt.","The lock returns after 15 seconds."))}
    }
}

struct RideLockSetting:View {
    @ObservedObject private var lock=RideTouchLock.shared
    var body:some View {Toggle(featureText("Regensperre automatisch während der Fahrt","Automatically lock touches during a ride"),isOn:$lock.enabled).tint(AppColor.accent)}
}
