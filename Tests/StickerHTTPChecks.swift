import Foundation

final class Stub:URLProtocol {
    static var status=200
    static var chunks=[Data("part1".utf8),Data("part2".utf8)]
    override class func canInit(with request:URLRequest)->Bool{true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func startLoading(){
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:Self.status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        for chunk in Self.chunks {client?.urlProtocol(self,didLoad:chunk)}
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
@main struct Checks {
    static func main() async throws {
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[Stub.self]
        let url=URL(string:"https://api.giphy.com/v1/stickers/trending")!
        let data=try await StickerHTTPClient(limit:10,configuration:config).load(url)
        precondition(String(data:data,encoding:.utf8)=="part1part2")
        precondition(CommentSticker.fromCommand("rv-sticker:giphy_ABC123")?.id=="giphy_ABC123")
        precondition(CommentSticker.fromId("own_uid_with_underscores_"+String(repeating:"a",count:32)) != nil)
        precondition(CommentSticker.fromId("https://evil.test/x.gif")==nil)
        do{_ = try await StickerHTTPClient(limit:9,configuration:config).load(url);fatalError("Oversize accepted")}catch StickerHTTPError.tooLarge{}
        Stub.status=429
        do{_ = try await StickerHTTPClient(limit:10,configuration:config).load(url);fatalError("Quota failure ignored")}catch StickerHTTPError.status(let code){precondition(code==429)}
        precondition(!StickerHTTPClient.allowed(URL(string:"https://evil.test/image.gif")!))
        precondition(!StickerHTTPClient.allowed(URL(string:"http://media.giphy.com/image.gif")!))
        let cancelled=Task{try await StickerHTTPClient(limit:10,configuration:config).load(url)};cancelled.cancel()
        do{_ = try await cancelled.value;fatalError("Cancellation ignored")}catch is CancellationError{}
        print("Sticker chunk loading, bounds and error checks passed")
    }
}
