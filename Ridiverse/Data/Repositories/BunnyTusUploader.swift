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
    /// Bei fortgesetzten Übertragungen: so viele Bytes waren vorher schon angekommen.
    private var sentBefore: [Int: Int64] = [:]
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
        let before = sentBefore[task.taskIdentifier] ?? 0
        Task { @MainActor in progress(Double(before + totalBytesSent) / Double(before + totalBytesExpectedToSend)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let continuation = continuations.removeValue(forKey: task.taskIdentifier)
        let progress = progressHandlers.removeValue(forKey: task.taskIdentifier)
        sentBefore.removeValue(forKey: task.taskIdentifier)
        let metadata = task.taskDescription.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        finalizing += 1
        Task { @MainActor in
            defer {
                self.finalizing -= 1
                self.finishEventsIfPossible()
            }
            do {
                if (task.response as? HTTPURLResponse)?.statusCode != 204 || error != nil {
                    // Abgebrochene Übertragung: Der Server weiß, wie viel schon da ist. Nur der Rest wird noch gesendet.
                    if try await self.resume(task, error: error, metadata: metadata, continuation: continuation, progress: progress) { return }
                }
                guard let payload = metadata?["payload"] as? [String: Any] else { throw Self.failure }
                try await Self.finalize(payload)
                self.removeFile(metadata)
                self.report(metadata, status: "processing")
                continuation?.resume()
            } catch {
                self.removeFile(metadata)
                // Ohne wartende Oberfläche (App wurde zwischendurch beendet) zeigt sonst niemand den Fehler an.
                if continuation == nil { self.report(metadata, status: "failed") }
                continuation?.resume(throwing: error)
            }
        }
    }

    private static let maxResumes = 6
    private static var failure: NSError {
        NSError(domain: "BunnyUpload", code: 4, userInfo: [NSLocalizedDescriptionKey: NSLocalizedString("upload_state_failed", comment: "Upload failed")])
    }

    @MainActor private func removeFile(_ metadata: [String: Any]?) {
        guard let name = metadata?["fileName"] as? String, !name.contains("/") else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }

    @MainActor private func report(_ metadata: [String: Any]?, status: String) {
        guard let payload = metadata?["payload"] as? [String: Any], let shortData = payload["shortData"] as? [String: Any], let id = payload["shortId"] as? String else { return }
        var video = ShortVideo(id: id, data: shortData)
        video.processingStatus = status
        VideoUploadStatus.shared.update(video)
    }

    /// Das Video ist schon beim Anbieter. Eine kurze Störung beim Abschluss darf es nicht verwerfen; der Server nimmt Wiederholungen an.
    private static func finalize(_ payload: [String: Any]) async throws {
        var pauses: [UInt64] = [2, 4, 8, 16]
        while true {
            do {
                _ = try await Functions.functions(region: "europe-west3").httpsCallable("finalizeShortUpload").call(payload)
                return
            } catch {
                let failure = error as NSError
                // Fachliche Absagen (ungültig, nicht gefunden, keine Rechte, Voraussetzung fehlt, abgemeldet) ändern sich durch Warten nicht.
                let isFinal = failure.domain == FunctionsErrorDomain && [3, 5, 7, 9, 16].contains(failure.code)
                guard !isFinal, !pauses.isEmpty else { throw error }
                try await Task.sleep(nanoseconds: pauses.removeFirst() * 1_000_000_000)
            }
        }
    }

    /// true, wenn der Rest in einer neuen Übertragung läuft; false, wenn beim Server schon alles angekommen ist.
    @MainActor private func resume(_ task: URLSessionTask, error: Error?, metadata: [String: Any]?,
                                   continuation: CheckedContinuation<Void, Error>?, progress: Progress?) async throws -> Bool {
        let failure: Error = error ?? Self.failure
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        let attempt = (metadata?["resumes"] as? NSNumber)?.intValue ?? 0
        guard (error as NSError?)?.code != NSURLErrorCancelled, error != nil || status == 409 || status == 423 || status >= 500, attempt < Self.maxResumes,
              var metadata, let name = metadata["fileName"] as? String, !name.contains("/"),
              let original = task.originalRequest, let url = original.url else { throw failure }
        let file = directory.appendingPathComponent(name)
        // `base` = Stelle im ganzen Video, an der diese Datei beginnt.
        let base = (metadata["base"] as? NSNumber)?.int64Value ?? 0
        guard let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value, size > 0 else { throw failure }
        let total = base + size
        guard let offset = await Self.offset(url: url, like: original), offset >= base, offset <= total else { throw failure }
        if offset == total { return false }

        var nextFile = file
        if offset > base {
            nextFile = directory.appendingPathComponent(UUID().uuidString + ".mp4")
            let target = nextFile
            do { try await Task.detached { try Self.copyRest(of: file, from: UInt64(offset - base), to: target) }.value }
            catch { try? FileManager.default.removeItem(at: target); throw error }
            try? FileManager.default.removeItem(at: file)
            metadata["fileName"] = nextFile.lastPathComponent
        }
        metadata["base"] = NSNumber(value: offset)
        // Nur Versuche ohne Fortschritt zählen.
        metadata["resumes"] = NSNumber(value: offset > base ? 0 : attempt + 1)
        var request = original
        request.setValue(String(offset), forHTTPHeaderField: "Upload-Offset")
        let next = session.uploadTask(with: request, fromFile: nextFile)
        next.taskDescription = String(data: try JSONSerialization.data(withJSONObject: metadata), encoding: .utf8)
        if let continuation { continuations[next.taskIdentifier] = continuation }
        if let progress { progressHandlers[next.taskIdentifier] = progress }
        sentBefore[next.taskIdentifier] = offset
        next.resume()
        return true
    }

    /// Fragt, wie viele Bytes der Server schon hat (TUS: HEAD → `Upload-Offset`).
    private static func offset(url: URL, like original: URLRequest) async -> Int64? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        for header in ["Tus-Resumable", "AuthorizationSignature", "AuthorizationExpire", "LibraryId", "VideoId"] {
            request.setValue(original.value(forHTTPHeaderField: header), forHTTPHeaderField: header)
        }
        for pause in [1, 3, 6, 12] as [UInt64] {
            try? await Task.sleep(nanoseconds: pause * 1_000_000_000)
            guard let (_, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { continue }
            if (200..<300).contains(http.statusCode), let value = http.value(forHTTPHeaderField: "Upload-Offset") { return Int64(value) }
            if [401, 403, 404, 410].contains(http.statusCode) { return nil }
        }
        return nil
    }

    private static func copyRest(of source: URL, from start: UInt64, to target: URL) throws {
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw failure }
        let input = try FileHandle(forReadingFrom: source), output = try FileHandle(forWritingTo: target)
        defer { try? input.close(); try? output.close() }
        try input.seek(toOffset: start)
        while true {
            let more = try autoreleasepool { () -> Bool in
                guard let data = try input.read(upToCount: 1 << 20), !data.isEmpty else { return false }
                try output.write(contentsOf: data)
                return true
            }
            if !more { return }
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
