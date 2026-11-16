import Foundation
import FirebaseFunctions
import FirebaseAuth

struct LibrarySticker: Identifiable { let id: String; let imageUrl: String }

@MainActor final class StickerLibraryRepository {
    static let shared=StickerLibraryRepository()
    private let functions = Functions.functions(region: "europe-west3")
    private var key: String?
    private var keyOwner:String?
    private var keyTask:Task<String,Error>?
    private func apiKey() async throws -> String {
        guard let uid=Auth.auth().currentUser?.uid else{throw URLError(.userAuthenticationRequired)}
        if keyOwner==uid,let key{return key}
        if keyOwner==uid,let task=keyTask{return try await task.value}
        keyTask?.cancel();key=nil;keyOwner=uid
        let task=Task<String,Error>{
            let callable=functions.httpsCallable("getCommentStickerConfig");callable.timeoutInterval=30
            let result=try await callable.call(["platform":"ios"])
            let value=(result.data as? [String:Any])?["giphyKey"] as? String ?? ""
            guard !value.isEmpty else{throw URLError(.userAuthenticationRequired)}
            return value
        }
        keyTask=task
        do{let value=try await task.value;if keyOwner==uid{key=value;keyTask=nil};return value}
        catch{if keyOwner==uid{keyTask=nil};throw error}
    }
    private func giphy(_ path: String, parameters: [URLQueryItem]) async throws -> [String:Any] {
        let key = try await apiKey()
        var url = URLComponents(string:"https://api.giphy.com/v1/\(path)")!
        url.queryItems = [URLQueryItem(name:"api_key",value:key),URLQueryItem(name:"rating",value:"g")] + parameters
        let bytes = try await Self.download(url.url!, maxBytes: 2_000_000)
        guard let result = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { throw URLError(.cannotParseResponse) }
        return result
    }
    func search(_ query: String, offset: Int = 0) async throws -> [LibrarySticker] {
        let endpoint = query.isEmpty ? "stickers/trending" : "stickers/search"
        var params = [URLQueryItem(name:"limit",value:"24"),URLQueryItem(name:"offset",value:String(offset))]
        if !query.isEmpty { params.append(URLQueryItem(name:"q",value:String(query.prefix(50)))) }
        let result = try await giphy(endpoint,parameters:params)
        return (result["data"] as? [[String:Any]] ?? []).compactMap { row in
            guard let id=row["id"] as? String,let images=row["images"] as? [String:Any],let image=images["fixed_height"] as? [String:Any],let url=image["url"] as? String else {return nil}
            return LibrarySticker(id:"giphy_\(id)",imageUrl:url)
        }
    }
    func media(_ id: String) async throws -> String {
        if id.hasPrefix("giphy_") {
            let result = try await giphy("gifs/\(id.dropFirst(6))",parameters:[])
            guard let row=result["data"] as? [String:Any],let images=row["images"] as? [String:Any],let image=images["fixed_height"] as? [String:Any],let url=image["url"] as? String else {throw URLError(.resourceUnavailable)}
            return url
        }
        let result = try await functions.httpsCallable("getCommentStickerMedia").call(["stickerId":id])
        guard let url=(result.data as? [String:Any])?["imageUrl"] as? String else {throw URLError(.resourceUnavailable)}
        return url
    }
    func own() async throws -> [LibrarySticker] {
        let result=try await functions.httpsCallable("getOwnCommentStickers").call()
        return ((result.data as? [String:Any])?["stickers"] as? [[String:Any]] ?? []).compactMap { row in
            guard let id=row["id"] as? String,let url=row["imageUrl"] as? String else{return nil}
            return LibrarySticker(id:id,imageUrl:url)
        }
    }
    func create(_ png: Data) async throws -> LibrarySticker {
        let result=try await functions.httpsCallable("createCommentSticker").call(["imageBase64":png.base64EncodedString()])
        guard let row=result.data as? [String:Any],let id=row["id"] as? String,let url=row["imageUrl"] as? String else{throw URLError(.cannotParseResponse)}
        return LibrarySticker(id:id,imageUrl:url)
    }
    static func download(_ url: URL, maxBytes: Int) async throws -> Data {
        try await StickerHTTPClient(limit:maxBytes).load(url)
    }
}
