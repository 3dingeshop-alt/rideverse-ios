import ActivityKit
import Foundation
import UIKit

/// Local updates only: no GPS coordinates, no ActivityKit push server or extra account reads.
@MainActor enum RideLiveActivity {
    @available(iOS 16.2, *) private enum Store {
        static var activity:Activity<RideActivityAttributes>?
        static var updatedAt:TimeInterval=0
    }
    static func update(speed:Double?,status:String,active:Bool){
        guard #available(iOS 16.2,*) else{return}
        guard active else{end();return}
        if Store.activity==nil {Store.activity=Activity<RideActivityAttributes>.activities.first}
        let now=ProcessInfo.processInfo.systemUptime
        guard now-Store.updatedAt>=10 || Store.activity==nil else{return}
        Store.updatedAt=now
        let state=RideActivityAttributes.ContentState(speed:speed.map{String(format:"%.0f",$0)} ?? "—",status:String(status.prefix(150)))
        let content=ActivityContent(state:state,staleDate:Date().addingTimeInterval(30))
        if let activity=Store.activity{Task{await activity.update(content)}}
        else if ActivityAuthorizationInfo().areActivitiesEnabled && UIApplication.shared.applicationState == .active {
            // New activities are requested while the user explicitly starts a ride in the app.
            Store.activity=try? Activity.request(attributes:RideActivityAttributes(startedAt:Date()),content:content,pushType:nil)
        }
    }
    static func end(){
        guard #available(iOS 16.2,*) else{return}
        let activities=Activity<RideActivityAttributes>.activities
        Store.activity=nil;Store.updatedAt=0
        Task{for activity in activities{await activity.end(nil,dismissalPolicy:.immediate)}}
    }
}
