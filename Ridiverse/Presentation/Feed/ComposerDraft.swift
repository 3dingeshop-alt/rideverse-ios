import Foundation
import CryptoKit

/// One account-scoped draft. Media stays in private, backup-excluded app storage.
enum ComposerDraft {
    private static func folder(_ uid:String)->URL {
        let id=SHA256.hash(data:Data(uid.utf8)).map{String(format:"%02x",$0)}.joined()
        var url=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ComposerDrafts/"+id,isDirectory:true)
        try? FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        var values=URLResourceValues();values.isExcludedFromBackup=true;try? url.setResourceValues(values)
        return url
    }
    static func caption(_ uid:String)->String {(try? String(contentsOf:folder(uid).appendingPathComponent("caption.txt"),encoding:.utf8)) ?? ""}
    static func saveCaption(_ value:String,_ uid:String){try? Data(value.prefix(5000).utf8).write(to:folder(uid).appendingPathComponent("caption.txt"),options:[.atomic,.completeFileProtection])}
    static func saveVideo(_ source:URL,_ uid:String)->URL? {
        let target=folder(uid).appendingPathComponent("video.mov")
        if source==target{return target}
        do {let incoming=folder(uid).appendingPathComponent("incoming.mov");try? FileManager.default.removeItem(at:incoming);try FileManager.default.copyItem(at:source,to:incoming);try? FileManager.default.removeItem(at:target);try FileManager.default.moveItem(at:incoming,to:target);renew(uid);return target}catch{return nil}
    }
    static func video(_ uid:String)->URL? {let url=folder(uid).appendingPathComponent("video.mov");return FileManager.default.fileExists(atPath:url.path) ? url:nil}
    static func saveImage(_ data:Data,_ uid:String){try? data.write(to:folder(uid).appendingPathComponent("image.jpg"),options:[.atomic,.completeFileProtection]);renew(uid)}
    static func image(_ uid:String)->Data? {try? Data(contentsOf:folder(uid).appendingPathComponent("image.jpg"))}
    /// Kennung des Entwurfs; ändert sich mit jedem neuen Video oder Bild. So löscht ein fertiger Upload nie den nächsten Entwurf.
    static func stamp(_ uid:String)->String {(try? String(contentsOf:folder(uid).appendingPathComponent("id.txt"),encoding:.utf8)) ?? ""}
    private static func renew(_ uid:String){try? Data(UUID().uuidString.utf8).write(to:folder(uid).appendingPathComponent("id.txt"),options:.atomic)}
    static func clear(_ uid:String,ifStamp stamp:String){if self.stamp(uid)==stamp{clear(uid)}}
    static func clear(_ uid:String){let directory=folder(uid);try? FileManager.default.removeItem(at:directory)}
}
