import AVFAudio
import UIKit
import SwiftUI
import FirebaseAuth
import FirebaseFunctions
import FirebaseMessaging
import UserNotifications

/// Plays real audible countdown audio only; never keeps the app alive using silence.
@MainActor final class CountdownAudio {
    static let shared=CountdownAudio()
    private var players:[String:AVAudioPlayer]=[:]
    var hasActiveAlarm:Bool {!deadlines.isEmpty}
    private var stops:[String:Task<Void,Never>]=[:]
    private var deadlines:[String:TimeInterval]=[:]
    private var observers:[NSObjectProtocol]=[]
    private init(){
        observers.append(NotificationCenter.default.addObserver(forName:UIApplication.didEnterBackgroundNotification,object:nil,queue:.main){[weak self] _ in Task{@MainActor in self?.updateSystemAlarm()}})
        observers.append(NotificationCenter.default.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main){_ in Task{@MainActor in SystemSafetyAlarm.stop()}})
    }
    private func updateSystemAlarm(){
        guard UIApplication.shared.applicationState != .active else {SystemSafetyAlarm.stop();return}
        let remaining=deadlines.filter{$0.key != "preview"}.values.map{$0-ProcessInfo.processInfo.systemUptime}.max() ?? 0
        let incoming=deadlines.keys.contains{$0 != "caller" && $0 != "preview"}
        if remaining>0 {SystemSafetyAlarm.start(seconds:remaining,incoming:incoming)} else {SystemSafetyAlarm.stop()}
    }
    func start(key:String,seconds:Double) {
        IntroSound.shared.stop(restorePlayback:false)
        stop(key:key)
        guard seconds>0,let url=Bundle.main.url(forResource:key=="caller" ? "rideverse-alarm":"rideverse-incoming",withExtension:key=="caller" ? "wav":"caf") else{return}
        deadlines[key]=ProcessInfo.processInfo.systemUptime+min(180,seconds)
        updateSystemAlarm()
        stops[key]=Task {try? await Task.sleep(nanoseconds:UInt64(min(180,seconds)*1_000_000_000));if !Task.isCancelled {self.stop(key:key)}}
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback,mode:.default,options:[.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let player=try AVAudioPlayer(contentsOf:url);player.numberOfLoops = -1;player.volume=1;player.prepareToPlay();player.play();players[key]=player
            AlarmAttention.shared.start(key)
        } catch { /* The countdown and server alert remain available when audio is interrupted. */ }
    }
    func stop(key:String) {
        deadlines.removeValue(forKey:key)
        updateSystemAlarm()
        stops.removeValue(forKey:key)?.cancel();players.removeValue(forKey:key)?.stop()
        AlarmAttention.shared.stop(key)
        if players.isEmpty {try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)}
    }
    func stopAll() {for key in Set(players.keys).union(deadlines.keys){stop(key:key)};SystemSafetyAlarm.stop()}
}
@MainActor final class PushDeviceRegistration:ObservableObject {
    static let shared=PushDeviceRegistration()
    @Published var apnsReady=false
    @Published var registrationFailed=false
    @Published var notificationsEnabled=false
    func register(token:String) async throws {
        guard Auth.auth().currentUser != nil else{return}
        let settings=await UNUserNotificationCenter.current().notificationSettings()
        notificationsEnabled=[.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus)
        _=try await Functions.functions(region:"europe-west3").httpsCallable("registerPushDevice").call([
            "token":token,"platform":"ios","apnsReady":apnsReady,"notificationsEnabled":notificationsEnabled,
            "appVersion":Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "incomingAlarmAudioVersion":2,
            "language":Locale.current.language.languageCode?.identifier ?? "en"
        ])
    }
    func resync() async {
        let settings=await UNUserNotificationCenter.current().notificationSettings()
        notificationsEnabled=[.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus)
        if let token=Messaging.messaging().fcmToken {try? await register(token:token)}
    }
    func unregister() async {
        if let token=Messaging.messaging().fcmToken {
            let endpoint=Functions.functions(region:"europe-west3").httpsCallable("unregisterPushDevice")
            endpoint.timeoutInterval=3
            _=try? await endpoint.call(["token":token])
        }
        // Signing out must also work offline or without an APNs registration.
        Messaging.messaging().deleteToken { _ in }
        CountdownAudio.shared.stopAll()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
struct PushReadinessView:View {
    @ObservedObject private var state=PushDeviceRegistration.shared
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(state.apnsReady ? featureText("Apple-Push-Registrierung vorhanden","Apple push registration available"):featureText("Apple-Push-Registrierung fehlt","Apple push registration unavailable"),systemImage:state.apnsReady ? "checkmark.circle":"bell.slash").font(.caption)
            if !state.apnsReady {Text(featureText("Bei deiner Sideloadly-Installation sind normale iPhone-Pushs derzeit nicht eingerichtet. Lokale SOS-Warnungen funktionieren unabhängig davon.","Ordinary iPhone pushes are not currently configured for this Sideloadly installation. Local SOS alerts work independently.")).font(.caption).foregroundColor(AppColor.textSecondary)}
            Text(featureText("Ton und Sperrbildschirm-Anzeige richten sich nach deinen iPhone-Einstellungen. Entfernte Mitteilungstöne können nicht unbegrenzt klingeln.","Sound and lock-screen display follow your iPhone settings. Remote notification sounds cannot ring indefinitely.")).font(.caption).foregroundColor(AppColor.textSecondary)
            if !state.notificationsEnabled {Button(featureText("Mitteilungseinstellungen öffnen","Open notification settings")){if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}}.font(.caption)}
        }.task {await state.resync()}
    }
}
