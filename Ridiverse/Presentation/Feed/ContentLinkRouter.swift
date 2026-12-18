import Foundation
import FirebaseFirestore

@MainActor final class ContentLinkRouter:ObservableObject {
    static let shared=ContentLinkRouter()
    @Published var request=0
    private(set) var kind=""
    private(set) var id=""
    func open(kind:String,id:String){if kind=="club"{if id.range(of:"^[A-Za-z0-9_-]{1,128}$",options:.regularExpression) != nil{ClubLinkRouter.shared.clubId=id};return};guard ["video","post","profile","chat"].contains(kind),id.range(of:"^[A-Za-z0-9_-]{1,160}$",options:.regularExpression) != nil else{return};self.kind=kind;self.id=id;request+=1}
    func fetch() async throws -> FeedItem? {
        let snapshot=try await Firestore.firestore().collection(kind=="video" ? "shorts":"posts").document(id).getDocument()
        guard let data=snapshot.data() else{return nil}
        return kind=="video" ? .video(ShortVideo(id:snapshot.documentID,data:data)):.post(Post(id:snapshot.documentID,data:data))
    }
}
