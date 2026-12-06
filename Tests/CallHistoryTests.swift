import Foundation

@main
struct CallHistoryTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("history.json")
        let store = CallHistoryStore(file: file)
        let a = "alice@xmpp.de", b = "bob@xmpp.de", peer = "contact@xmpp.de"
        let start = Date(timeIntervalSince1970: 1000)
        func begin(_ sid: String, incoming: Bool, account: String = "alice@xmpp.de") {
            store.begin(id: UUID(), account: account, peer: peer, sessionID: sid, incoming: incoming, video: false, at: start)
        }
        begin("answered", incoming: true)
        begin("answered", incoming: true)
        precondition(store.snapshot(accounts: [a]).count == 1, "Duplicate pushes created duplicate calls")
        store.connected(account: a, peer: peer, sessionID: "answered", at: start.addingTimeInterval(10))
        store.connected(account: a, peer: peer, sessionID: "answered", at: start.addingTimeInterval(20))
        store.finish(account: a, peer: peer, sessionID: "answered", locallyEnded: false, answered: true, at: start.addingTimeInterval(75))
        store.finish(account: a, peer: peer, sessionID: "answered", locallyEnded: true, answered: false)
        store.missed(account: a, peer: peer, sessionID: "answered", video: true, at: start)
        let completed = store.snapshot(accounts: [a])[0]
        precondition(completed.status == .completed && completed.duration == 65 && !completed.unread, "Duplicate completion or late push changed a connected call")
        begin("missed", incoming: true)
        store.finish(account: a, peer: peer, sessionID: "missed", locallyEnded: false, answered: false)
        begin("declined", incoming: true)
        store.finish(account: a, peer: peer, sessionID: "declined", locallyEnded: true, answered: false)
        begin("remote-declined", incoming: false)
        store.finish(account: a, peer: peer, sessionID: "remote-declined", locallyEnded: false, answered: false, remotelyDeclined: true)
        begin("failed-answer", incoming: true)
        store.finish(account: a, peer: peer, sessionID: "failed-answer", locallyEnded: false, answered: true)
        begin("other-device", incoming: true)
        store.finish(account: a, peer: peer, sessionID: "other-device", locallyEnded: false, answered: false, elsewhere: true)
        begin("cancelled", incoming: false)
        store.finish(account: a, peer: peer, sessionID: "cancelled", locallyEnded: true, answered: false)
        begin("failed", incoming: false)
        store.finish(account: a, peer: peer, sessionID: "failed", locallyEnded: false, answered: false)
        begin("missed", incoming: true, account: b)
        let list = store.snapshot(accounts: [a])
        let statuses = Dictionary(uniqueKeysWithValues: list.map { ($0.sessionID, $0.status) })
        precondition(statuses["missed"] == .missed && statuses["declined"] == .declined && statuses["failed-answer"] == .failed)
        precondition(statuses["remote-declined"] == .declined, "Remote rejection was stored as a failed outgoing call")
        let persistedDecline = CallHistoryStore(file: file).snapshot(accounts: [a]).first { $0.sessionID == "remote-declined" }
        precondition(persistedDecline?.status == .declined && persistedDecline?.duration == nil && persistedDecline?.unread == false)
        precondition(statuses["other-device"] == .answeredElsewhere && statuses["cancelled"] == .cancelled && statuses["failed"] == .failed)
        precondition(list.filter { $0.unread }.count == 1, "Declined or answered-elsewhere calls appeared as unread missed calls")
        store.markRead(accounts: [a])
        precondition(!store.snapshot(accounts: [a]).contains { $0.unread })
        let bID = store.snapshot(accounts: [b])[0].id
        store.remove(id: bID, account: a)
        precondition(store.snapshot(accounts: [b]).count == 1, "Deletion crossed an account boundary")
        begin("survives-clear", incoming: true)
        store.clear(accounts: [a])
        precondition(store.snapshot(accounts: [a]).map { $0.sessionID } == ["survives-clear"], "Clearing history deleted an active call")
        let reloaded = CallHistoryStore(file: file)
        precondition(reloaded.snapshot(accounts: [a])[0].status == .missed && reloaded.snapshot(accounts: [a])[0].unread)
        precondition(reloaded.snapshot(accounts: [b])[0].status == .missed, "Restart did not recover an unanswered incoming call")
        reloaded.clear(accounts: [b], includingOngoing: true)
        precondition(reloaded.snapshot(accounts: [b]).isEmpty && reloaded.snapshot(accounts: [a]).count == 1)

        let activeFile = folder.appendingPathComponent("active.json")
        let active = CallHistoryStore(file: activeFile)
        active.begin(id: UUID(), account: a, peer: peer, sessionID: "interrupted", incoming: false, video: true, at: start)
        active.connected(account: a, peer: peer, sessionID: "interrupted", at: start)
        let afterRestart = CallHistoryStore(file: activeFile).snapshot(accounts: [a])[0]
        precondition(afterRestart.status == .interrupted && afterRestart.duration == nil, "Restart invented hours of call duration")

        let concurrent = CallHistoryStore(file: folder.appendingPathComponent("concurrent.json"))
        DispatchQueue.concurrentPerform(iterations: 60) { i in
            concurrent.begin(id: UUID(), account: a, peer: peer, sessionID: String(i), incoming: true, video: false)
            concurrent.finish(account: a, peer: peer, sessionID: String(i), locallyEnded: false, answered: false)
        }
        precondition(concurrent.snapshot(accounts: [a]).count == 60)
        precondition(CallHistoryStore(file: folder.appendingPathComponent("concurrent.json")).snapshot(accounts: [a]).count == 60, "Concurrent updates lost persisted entries")
        let corrupt = folder.appendingPathComponent("corrupt.json")
        let original = Data("not JSON".utf8)
        try original.write(to: corrupt)
        let damaged = CallHistoryStore(file: corrupt)
        damaged.begin(id: UUID(), account: a, peer: peer, sessionID: "new", incoming: false, video: false)
        let retained = try Data(contentsOf: corrupt)
        precondition(damaged.storageUnavailable && retained == original, "Unreadable history was silently destroyed")
        print("Call history PASS: persistence, concurrent calls, duplicate pushes, duration, outcomes, account isolation, badges, restart recovery and corrupt-file preservation")
    }
}
