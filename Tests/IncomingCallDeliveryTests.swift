import Foundation

@main
struct IncomingCallDeliveryTests {
    static func main() {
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
