import Foundation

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
        progress: @MainActor @Sendable (Double) -> Void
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

        let file = try FileHandle(forReadingFrom: fileURL)
        defer { try? file.close() }
        var offset: Int64 = 0
        while offset < Int64(fileSize) {
            let wanted = min(chunkSize, fileSize - Int(offset))
            guard let chunk = try file.read(upToCount: wanted), !chunk.isEmpty else {
                throw NSError(domain: "BunnyUpload", code: 3, userInfo: [NSLocalizedDescriptionKey: "Die Videodatei endete unerwartet."])
            }
            var patchRequest = URLRequest(url: uploadURL)
            patchRequest.httpMethod = "PATCH"
            patchRequest.timeoutInterval = 180
            patchRequest.httpBody = chunk
            patchRequest.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
            patchRequest.setValue(String(offset), forHTTPHeaderField: "Upload-Offset")
            patchRequest.setValue("application/offset+octet-stream", forHTTPHeaderField: "Content-Type")
            setAuthHeaders(on: &patchRequest, credentials: credentials)
            let (_, patchResponse) = try await URLSession.shared.data(for: patchRequest)
            guard let patchHTTP = patchResponse as? HTTPURLResponse, patchHTTP.statusCode == 204 else {
                throw NSError(domain: "BunnyUpload", code: 4, userInfo: [NSLocalizedDescriptionKey: "Bunny-Upload fehlgeschlagen."])
            }
            offset += Int64(chunk.count)
            await progress(Double(offset) / Double(fileSize))
        }
    }

    private static func setAuthHeaders(on request: inout URLRequest, credentials: BunnyUploadCredentials) {
        request.setValue(credentials.signature, forHTTPHeaderField: "AuthorizationSignature")
        request.setValue(String(credentials.expirationTime), forHTTPHeaderField: "AuthorizationExpire")
        request.setValue(credentials.libraryId, forHTTPHeaderField: "LibraryId")
        request.setValue(credentials.videoId, forHTTPHeaderField: "VideoId")
    }
}
