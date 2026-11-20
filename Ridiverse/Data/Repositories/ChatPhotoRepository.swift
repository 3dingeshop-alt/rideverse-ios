import Foundation
import FirebaseFunctions
import FirebaseAuth

@MainActor final class ChatPhotoRepository {
    static let shared = ChatPhotoRepository()
    private let cache = NSCache<NSString, NSData>()
    private var api: Functions { Functions.functions(region: "europe-west3") }
    init() { cache.totalCostLimit = 12 * 1024 * 1024 }
    func send(_ bytes: Data, conversationId: String) async throws {
        _ = try await api.httpsCallable("sendChatPhoto").call(["conversationId":conversationId,"image":bytes.base64EncodedString(),"requestId":UUID().uuidString])
    }
    func load(id: String) async throws -> Data {
        guard let uid = Auth.auth().currentUser?.uid else { throw ChatError.notSignedIn }
        let key = "\(uid):\(id)" as NSString
        if let bytes = cache.object(forKey:key) { return bytes as Data }
        let response = try await api.httpsCallable("getChatPhoto").call(["id":id])
        guard let row = response.data as? [String:Any], let encoded = row["image"] as? String, let bytes = Data(base64Encoded:encoded) else { throw URLError(.cannotDecodeContentData) }
        cache.setObject(bytes as NSData, forKey:key, cost:bytes.count)
        return bytes
    }
}
