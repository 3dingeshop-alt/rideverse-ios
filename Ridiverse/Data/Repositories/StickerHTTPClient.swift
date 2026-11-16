import Foundation

enum StickerHTTPError: Error { case invalidURL, tooLarge, status(Int) }

/// Chunks are accumulated on the URLSession delegate queue, never byte-by-byte on the UI actor.
final class StickerHTTPClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let configuration: URLSessionConfiguration
    private let lock=NSLock()
    private var continuation:CheckedContinuation<Data,Error>?
    private var session:URLSession?
    private var buffer=Data()
    private var finished=false
    init(limit:Int,configuration:URLSessionConfiguration = .ephemeral){self.limit=limit;self.configuration=configuration}
    static func allowed(_ url:URL)->Bool {
        guard url.scheme=="https",url.user==nil,let host=url.host else{return false}
        return host=="api.giphy.com" || host=="i.giphy.com" || host.range(of:"^media[0-9]*\\.giphy\\.com$",options:.regularExpression) != nil || host=="firebasestorage.googleapis.com"
    }
    func load(_ url:URL) async throws -> Data {
        guard Self.allowed(url) else{throw StickerHTTPError.invalidURL}
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{pending in
                lock.lock()
                if finished {lock.unlock();pending.resume(throwing:CancellationError());return}
                continuation=pending
                configuration.urlCache=nil;configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.timeoutIntervalForRequest=15;configuration.timeoutIntervalForResource=30
                let connection=URLSession(configuration:configuration,delegate:self,delegateQueue:nil)
                session=connection
                let task=connection.dataTask(with:url)
                lock.unlock();task.resume()
            }
        },onCancel:{self.finish(.failure(CancellationError()))})
    }
    private func finish(_ result:Result<Data,Error>){
        lock.lock();guard !finished else{lock.unlock();return};finished=true
        let pending=continuation,connection=session;continuation=nil;session=nil;buffer=Data()
        lock.unlock();connection?.invalidateAndCancel();pending?.resume(with:result)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping(URLSession.ResponseDisposition)->Void){
        guard let response=response as? HTTPURLResponse else{completionHandler(.cancel);finish(.failure(StickerHTTPError.invalidURL));return}
        guard response.statusCode==200 else{completionHandler(.cancel);finish(.failure(StickerHTTPError.status(response.statusCode)));return}
        guard response.expectedContentLength<=Int64(limit) else{completionHandler(.cancel);finish(.failure(StickerHTTPError.tooLarge));return}
        completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){
        lock.lock();guard !finished else{lock.unlock();return}
        if data.count>limit-buffer.count{lock.unlock();finish(.failure(StickerHTTPError.tooLarge));return}
        buffer.append(data);lock.unlock()
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        if let error{finish(.failure(error));return}
        lock.lock();let result=buffer;lock.unlock();finish(.success(result))
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){
        guard let url=request.url,Self.allowed(url) else{completionHandler(nil);finish(.failure(StickerHTTPError.invalidURL));return}
        completionHandler(request)
    }
}
