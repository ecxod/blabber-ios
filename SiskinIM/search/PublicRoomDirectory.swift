import Foundation
import Shared

struct PublicRoomDirectory: Codable {
    let schemaVersion: Int
    let updatedAt: String
    let rooms: [Room]

    struct Room: Codable {
        let address: String
        let name: String
        let description: String
        let language: String
        let nusers: Int
        let isOpen: Bool
    }

    func search(_ query: String) -> [Room] {
        let words = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).split(whereSeparator: { $0.isWhitespace })
        return Array(rooms.lazy.filter { room in
            let haystack = [room.address, room.name, room.description, room.language].joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return words.allSatisfy { haystack.contains($0) }
        }.prefix(200))
    }

    static let endpoint = URL(string: "https://xmpp.de/api/public-rooms/rooms.json.gz")!
    private static let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("public-room-directory.json")

    static func decode(_ data: Data) throws -> PublicRoomDirectory {
        guard data.count <= 40 * 1024 * 1024 else { throw DirectoryError.invalidSnapshot }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let snapshot = try decoder.decode(Self.self, from: data)
        guard snapshot.schemaVersion == 1, !snapshot.rooms.isEmpty, snapshot.rooms.count <= 100000,
              snapshot.rooms.allSatisfy({ room in
                  let pieces = room.address.split(separator: "@", omittingEmptySubsequences: false)
                  return pieces.count == 2 && pieces.allSatisfy { !$0.isEmpty } && !room.address.contains("/") && !room.address.contains(where: { $0.isWhitespace })
              }) else { throw DirectoryError.invalidSnapshot }
        return snapshot
    }

    enum DirectoryError: Error { case invalidSnapshot, unavailable }

    /// Fetch only this fixed snapshot URL. Search words never enter a request.
    static func load(completion: @escaping (Result<PublicRoomDirectory, Error>, Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let cachedData = try? Data(contentsOf: cache)
            let cached = cachedData.flatMap { try? decode($0) }
            if let cached = cached {
                DispatchQueue.main.async { completion(.success(cached), true) }
                let date = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let date = date, Date().timeIntervalSince(date) < 86400 { return }
            }
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 30
            request.httpShouldHandleCookies = false
            DeploymentHTTP.session.dataTask(with: request) { data, response, error in
                do {
                    guard error == nil, let response = response as? HTTPURLResponse, response.statusCode == 200,
                          let data = data else { throw error ?? DirectoryError.unavailable }
                    let snapshot = try decode(data)
                    try data.write(to: cache, options: .atomic)
                    DispatchQueue.main.async { completion(.success(snapshot), false) }
                } catch {
                    if cached == nil { DispatchQueue.main.async { completion(.failure(error), false) } }
                }
            }.resume()
        }
    }
}
