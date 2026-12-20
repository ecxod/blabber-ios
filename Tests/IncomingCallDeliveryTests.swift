import Foundation

@main
struct IncomingCallDeliveryTests {
    static func main() {
        // Android prefixes the wire ID; replying with the SID cannot discover
        // the receiving device. Audio and video must retain the exact wire ID.
        for media in [["audio"], ["audio", "video"]] {
            precondition(IncomingCallDelivery.receiptID(stanzaID: "jm-propose-call-123",
                proposalID: "call-123", media: media, requested: true, liveIncoming: true) == "jm-propose-call-123")
        }
        for media in [[], ["screen"], ["audio", "unknown"]] as [[String]] {
            precondition(IncomingCallDelivery.receiptID(stanzaID: "wire", proposalID: "sid",
                media: media, requested: true, liveIncoming: true) == nil)
        }
        for (requested, live) in [(false, true), (true, false)] {
            precondition(IncomingCallDelivery.receiptID(stanzaID: "wire", proposalID: "sid",
                media: ["audio"], requested: requested, liveIncoming: live) == nil)
        }
        for id in [nil, "", String(repeating: "x", count: 1025)] as [String?] {
            precondition(IncomingCallDelivery.receiptID(stanzaID: id, proposalID: "sid",
                media: ["audio"], requested: true, liveIncoming: true) == nil)
        }
        // A new call must reach normal registration for either delivery source.
        for source in [IncomingCallDelivery.Source.liveConnection, .pushKit] {
            var completed = false
            let reused = IncomingCallDelivery.completeExisting(uuid: nil, source: source,
                reportPush: { _, _ in fatalError("A new call has no existing UUID to report") },
                completion: { completed = true })
            precondition(!reused && !completed)
        }
        let uuid = UUID()
        var completions = 0
        // A duplicate live message is idempotent and must not reject the call.
        precondition(IncomingCallDelivery.completeExisting(uuid: uuid, source: .liveConnection,
            reportPush: { _, _ in fatalError("Live duplicates must not report a second incoming call") },
            completion: { completions += 1 }))
        precondition(completions == 1)
        // A delayed push reports the *existing* UUID, never a new call. Finish
        // only after the CallKit callback, including an already-exists response.
        var reported: [UUID] = []
        var callback: (() -> Void)?
        precondition(IncomingCallDelivery.completeExisting(uuid: uuid, source: .pushKit,
            reportPush: { id, finished in reported.append(id); callback = finished },
            completion: { completions += 1 }))
        precondition(reported == [uuid] && completions == 1)
        callback?()
        precondition(completions == 2)
        // Repeated PushKit retries retain the same identity and each complete.
        for _ in 0..<3 {
            IncomingCallDelivery.completeExisting(uuid: uuid, source: .pushKit,
                reportPush: { id, finished in reported.append(id); finished() },
                completion: { completions += 1 })
        }
        precondition(reported == Array(repeating: uuid, count: 4) && completions == 5)
        print("Incoming call delivery PASS: new/live/push calls, repeated push UUIDs, callback ordering")
    }
}
