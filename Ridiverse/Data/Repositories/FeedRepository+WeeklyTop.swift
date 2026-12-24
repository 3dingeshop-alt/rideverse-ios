import Foundation
import FirebaseFirestore
import FirebaseFunctions

/// „Top der Woche“ ab V15.1: Wer teilnimmt, legt der Server fest (`functions/weekly-top.js`).
extension FeedRepository {
    /// Teilnehmende Videos in der Rangfolge des Servers. Wirft auch, solange die Funktion noch nicht veröffentlicht ist.
    func getWeeklyTopFromServer() async throws -> [ShortVideo] {
        let callable = Functions.functions(region: "europe-west3").httpsCallable("getWeeklyTop")
        callable.timeoutInterval = 15
        let result = try await callable.call()
        guard let data = result.data as? [String: Any], let rows = data["videos"] as? [[String: Any]] else {
            throw NSError(domain: "WeeklyTop", code: 500)
        }
        return rows.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            return ShortVideo(id: id, data: row)
        }
    }

    /// Ein einzelnes öffentliches Video mit aktuellem Stand (auch dem eigenen Like); nil, wenn es nicht mehr existiert.
    func getPublicShort(id: String) async throws -> ShortVideo? {
        let document = try await Firestore.firestore().collection("shorts").document(id).getDocument()
        return document.data().map { ShortVideo(id: id, data: $0) }
    }
}
