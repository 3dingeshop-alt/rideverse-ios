import AVFoundation
import AudioToolbox
import UIKit

/// iOS controls hardware volume and background torch access. No private volume APIs.
@MainActor final class AlarmAttention {
    static let shared=AlarmAttention()
    private var keys:Set<String>=[]
    private var pulse:Task<Void,Never>?
    private var torchOn=false
    static func allowFlash() async -> Bool {
        let granted=await AVCaptureDevice.requestAccess(for:.video)
        UserDefaults.standard.set(granted,forKey:"sos-flash")
        return granted
    }
    /// Fragt den Kamerazugriff (für den SOS-Blitz) vorab ab – nie mitten im Notfall. Bereits erteilter Zugriff schaltet den Blitz frei.
    static func prepareFlash(){
        switch AVCaptureDevice.authorizationStatus(for:.video){
        case .notDetermined: Task{_=await allowFlash()}
        case .authorized: if UserDefaults.standard.object(forKey:"sos-flash")==nil {UserDefaults.standard.set(true,forKey:"sos-flash")}
        default: break
        }
    }
    func start(_ key:String){
        keys.insert(key)
        guard pulse == nil else{return}
        pulse=Task {while !Task.isCancelled {
            if UIApplication.shared.applicationState == .active {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                if UserDefaults.standard.bool(forKey:"sos-flash") {setTorch(true)}
            }
            try? await Task.sleep(nanoseconds:400_000_000);setTorch(false)
            try? await Task.sleep(nanoseconds:1_600_000_000)
        }}
    }
    func stop(_ key:String){keys.remove(key);if keys.isEmpty{pulse?.cancel();pulse=nil;setTorch(false)}}
    private func setTorch(_ enabled:Bool){
        guard enabled || torchOn else{return}
        guard AVCaptureDevice.authorizationStatus(for:.video) == .authorized,let device=AVCaptureDevice.default(for:.video),device.hasTorch else{return}
        do{try device.lockForConfiguration();defer{device.unlockForConfiguration()};device.torchMode=enabled ? .on:.off;torchOn=enabled}catch{}
    }
}
