import AVFAudio
import UIKit

/// Ambient obeys the iPhone's Ring/Silent switch and hardware output volume.
@MainActor final class IntroSound:NSObject,AVAudioPlayerDelegate {
    static let shared=IntroSound()
    private var player:AVAudioPlayer?
    private var ownsAmbient=false
    func start(at seconds:Double) {
        stop()
        guard UIApplication.shared.applicationState == .active,!CountdownAudio.shared.hasActiveAlarm,
              seconds>=0,seconds<6.5,let url=Bundle.main.url(forResource:"rideverse-intro",withExtension:"wav") else{return}
        do {
            let session=AVAudioSession.sharedInstance()
            try session.setCategory(.ambient,mode:.default);ownsAmbient=true
            try session.setActive(true)
            let sound=try AVAudioPlayer(contentsOf:url);sound.delegate=self;sound.currentTime=seconds
            player=sound;sound.prepareToPlay();sound.play()
        }catch{stop()}
    }
    func stop(restorePlayback:Bool=true) {
        player?.stop();player=nil
        guard ownsAmbient else{return};ownsAmbient=false
        let session=AVAudioSession.sharedInstance()
        if restorePlayback,session.category == .ambient,!CountdownAudio.shared.hasActiveAlarm {
            try? session.setCategory(.playback,mode:.moviePlayback)
            try? session.setActive(UIApplication.shared.applicationState == .active)
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool){Task{@MainActor in self.stop()}}
}
