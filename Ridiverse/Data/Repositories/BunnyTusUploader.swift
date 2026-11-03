import Foundation
import FirebaseFunctions

struct BunnyUploadCredentials {
    let libraryId: String
    let videoId: String
    let expirationTime: Int64
    let signature: String
    let videoUrl: String
    let thumbnailUrl: String
}

enum BunnyTusUploader {
    private static let endpoint = URL(string: "https://video.bunnycdn.com/tusupload")!
    private static let chunkSize = 8 * 1024 * 1024

    static func upload(
        fileURL: URL,
        title: String,
        credentials: BunnyUploadCredentials,
        finalizePayload: [String: Any],
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws {
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
        guard let fileSize = values.fileSize, fileSize > 0 else {
            throw NSError(domain: "BunnyUpload", code: 1, userInfo: [NSLocalizedDescriptionKey: "Die Videodatei kann nicht gelesen werden."])
        }
        let metadataValues = [
            ("filetype", "video/mp4"),
            ("title", title.isEmpty ? "RideVerse video" : String(title.prefix(180))),
            ("thumbnailTime", "0"),
        ]
        let metadata = metadataValues.map { item in
            "\(item.0) \(Data(item.1.utf8).base64EncodedString())"
        }.joined(separator: ",")

        var createRequest = URLRequest(url: endpoint)
        createRequest.httpMethod = "POST"
        createRequest.timeoutInterval = 60
        createRequest.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
        createRequest.setValue(String(fileSize), forHTTPHeaderField: "Upload-Length")
        createRequest.setValue(metadata, forHTTPHeaderField: "Upload-Metadata")
        setAuthHeaders(on: &createRequest, credentials: credentials)
        let (_, createResponse) = try await URLSession.shared.data(for: createRequest)
        guard let createHTTP = createResponse as? HTTPURLResponse,
              createHTTP.statusCode == 201,
              let location = createHTTP.value(forHTTPHeaderField: "Location"),
              let uploadURL = URL(string: location, relativeTo: endpoint)?.absoluteURL else {
            throw NSError(domain: "BunnyUpload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Bunny konnte den Upload nicht starten."])
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PATCH"
        request.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
        request.setValue("0", forHTTPHeaderField: "Upload-Offset")
        request.setValue("application/offset+octet-stream", forHTTPHeaderField: "Content-Type")
        setAuthHeaders(on: &request, credentials: credentials)
        try await BunnyBackgroundUploader.shared.upload(request: request, fileURL: fileURL, payload: finalizePayload, progress: progress)
    }

    private static func setAuthHeaders(on request: inout URLRequest, credentials: BunnyUploadCredentials) {
        request.setValue(credentials.signature, forHTTPHeaderField: "AuthorizationSignature")
        request.setValue(String(credentials.expirationTime), forHTTPHeaderField: "AuthorizationExpire")
        request.setValue(credentials.libraryId, forHTTPHeaderField: "LibraryId")
        request.setValue(credentials.videoId, forHTTPHeaderField: "VideoId")
    }
}

// File-based background transfers survive suspension and system-initiated termination.
// iOS cancels them when the user explicitly force-quits the app.
final class BunnyBackgroundUploader: NSObject, URLSessionTaskDelegate {
    static let shared = BunnyBackgroundUploader()
    static let identifier = "com.scootverse.app.bunny-upload"
    typealias Progress = @MainActor @Sendable (Double) -> Void
    private var continuations: [Int: CheckedContinuation<Void, Error>] = [:]
    private var progressHandlers: [Int: Progress] = [:]
    var completionHandler: (() -> Void)?
    private var finalizing = 0
    private var eventsFinished = false
    lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 24 * 60 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VideoUploads", isDirectory: true)
    }
    func restorePendingStatuses() {
        session.getAllTasks { tasks in
            Task { @MainActor in
                for task in tasks {
                    guard let data = task.taskDescription?.data(using: .utf8),
                          let metadata = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let payload = metadata["payload"] as? [String: Any],
                          let shortData = payload["shortData"] as? [String: Any],
                          let id = payload["shortId"] as? String else { continue }
                    var video = ShortVideo(id: id, data: shortData)
                    video.processingStatus = "uploading"
                    VideoUploadStatus.shared.update(video)
                }
            }
        }
    }
    func upload(request: URLRequest, fileURL: URL, payload: [String: Any], progress: @escaping Progress) async throws {
        let folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".mp4"
        let persistentFile = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: fileURL, to: persistentFile)
        let description = String(data: try JSONSerialization.data(withJSONObject: ["payload": payload, "fileName": name]), encoding: .utf8)!
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                let task = self.session.uploadTask(with: request, fromFile: persistentFile)
                task.taskDescription = description
                self.continuations[task.taskIdentifier] = continuation
                self.progressHandlers[task.taskIdentifier] = progress
                task.resume()
            }
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0, let progress = progressHandlers[task.taskIdentifier] else { return }
        Task { @MainActor in progress(Double(totalBytesSent) / Double(totalBytesExpectedToSend)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let continuation = continuations.removeValue(forKey: task.taskIdentifier)
        progressHandlers.removeValue(forKey: task.taskIdentifier)
        let metadata = task.taskDescription.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        finalizing += 1
        Task { @MainActor in
            defer {
                if let name = metadata?["fileName"] as? String, !name.contains("/") { try? FileManager.default.removeItem(at: self.directory.appendingPathComponent(name)) }
                self.finalizing -= 1
                self.finishEventsIfPossible()
            }
            do {
                if let error { throw error }
                guard (task.response as? HTTPURLResponse)?.statusCode == 204,
                      let payload = metadata?["payload"] as? [String: Any] else {
                    throw NSError(domain: "BunnyUpload", code: 4, userInfo: [NSLocalizedDescriptionKey: NSLocalizedString("upload_state_failed", comment: "Upload failed")])
                }
                _ = try await Functions.functions(region: "europe-west3").httpsCallable("finalizeShortUpload").call(payload)
                if let shortData = payload["shortData"] as? [String: Any], let id = payload["shortId"] as? String {
                    var video = ShortVideo(id: id, data: shortData)
                    video.processingStatus = "processing"
                    VideoUploadStatus.shared.update(video)
                }
                continuation?.resume()
            } catch { continuation?.resume(throwing: error) }
        }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        eventsFinished = true
        finishEventsIfPossible()
    }
    private func finishEventsIfPossible() {
        guard eventsFinished && finalizing == 0 else { return }
        eventsFinished = false
        let handler = completionHandler
        completionHandler = nil
        handler?()
    }
}
