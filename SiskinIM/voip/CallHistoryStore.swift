import Foundation

/// Local call metadata only; never part of Sentry payloads or XMPP messages.
final class CallHistoryStore {
    enum Direction: String, Codable { case incoming, outgoing }
    enum Status: String, Codable { case ongoing, completed, missed, declined, cancelled, failed, interrupted, answeredElsewhere }
    struct Entry: Codable, Identifiable {
        let id: UUID
        let account: String
        let peer: String
        let sessionID: String
        let direction: Direction
        let video: Bool
        let startedAt: Date
        var connectedAt: Date?
        var endedAt: Date?
        var status: Status
        var unread: Bool
        var duration: TimeInterval? {
            guard let start = connectedAt, let end = endedAt else { return nil }
            return max(0, end.timeIntervalSince(start))
        }
    }
    static let changed = Notification.Name("BlabberCallHistoryChanged")
    static let shared = CallHistoryStore(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Calls/history.json"))
    private let file: URL
    private let lock = NSRecursiveLock()
    private var entries: [Entry]
    private var loadFailed = false
    private var saveFailed = false
    var storageUnavailable: Bool { lock.lock(); defer { lock.unlock() }; return saveFailed }

    init(file: URL) {
        self.file = file
        do { entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file)) }
        catch {
            entries = []
            // Never replace an unreadable/corrupt existing history with an empty file.
            loadFailed = FileManager.default.fileExists(atPath: file.path)
            saveFailed = loadFailed
        }
        var recovered = false
        for i in entries.indices where entries[i].status == .ongoing {
            entries[i].status = entries[i].connectedAt != nil ? .interrupted : (entries[i].direction == .incoming ? .missed : .failed)
            entries[i].unread = entries[i].status == .missed
            recovered = true
        }
        if recovered { persist() }
    }
    private func persist() {
        guard !loadFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try JSONEncoder().encode(entries).write(to: file, options: options)
            saveFailed = false
        } catch { saveFailed = true }
    }
    private func mutate(_ action: () -> Bool) {
        lock.lock()
        let changed = action()
        if changed { persist() }
        lock.unlock()
        if changed { DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: self) } }
    }
    func snapshot(accounts: Set<String>) -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return entries.filter { accounts.contains($0.account) }.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
    }
    func begin(id: UUID, account: String, peer: String, sessionID: String, incoming: Bool, video: Bool, at date: Date = Date()) {
        mutate {
            guard !self.entries.contains(where: { $0.account == account && $0.peer == peer && $0.sessionID == sessionID }) else { return false }
            self.entries.append(Entry(id: id, account: account, peer: peer, sessionID: sessionID, direction: incoming ? .incoming : .outgoing, video: video, startedAt: date, status: .ongoing, unread: false))
            return true
        }
    }
    func connected(account: String, peer: String, sessionID: String, at date: Date = Date()) {
        mutate {
            guard let i = self.index(account, peer, sessionID), self.entries[i].status == .ongoing, self.entries[i].connectedAt == nil else { return false }
            self.entries[i].connectedAt = max(self.entries[i].startedAt, date)
            return true
        }
    }
    func finish(account: String, peer: String, sessionID: String, locallyEnded: Bool, answered: Bool, elsewhere: Bool = false, remotelyDeclined: Bool = false, at date: Date = Date()) {
        mutate {
            guard let i = self.index(account, peer, sessionID), self.entries[i].status == .ongoing else { return false }
            let item = self.entries[i]
            let status: Status
            if item.connectedAt != nil { status = .completed }
            else if elsewhere { status = .answeredElsewhere }
            else if locallyEnded { status = item.direction == .incoming ? .declined : .cancelled }
            else if remotelyDeclined && item.direction == .outgoing { status = .declined }
            else if item.direction == .incoming && !answered { status = .missed }
            else { status = .failed }
            self.entries[i].status = status
            self.entries[i].endedAt = max(item.connectedAt ?? item.startedAt, date)
            self.entries[i].unread = status == .missed
            return true
        }
    }
    /// A delayed notification must never overwrite a call already answered here.
    func missed(account: String, peer: String, sessionID: String, video: Bool, at date: Date) {
        mutate {
            guard self.index(account, peer, sessionID) == nil else { return false }
            self.entries.append(Entry(id: UUID(), account: account, peer: peer, sessionID: sessionID, direction: .incoming, video: video, startedAt: date, endedAt: date, status: .missed, unread: true))
            return true
        }
    }
    func markRead(accounts: Set<String>) {
        mutate {
            var changed = false
            for i in self.entries.indices where accounts.contains(self.entries[i].account) && self.entries[i].unread { self.entries[i].unread = false; changed = true }
            return changed
        }
    }
    func remove(id: UUID, account: String) {
        mutate {
            let old = self.entries.count
            self.entries.removeAll { $0.id == id && $0.account == account && $0.status != .ongoing }
            return old != self.entries.count
        }
    }
    func clear(accounts: Set<String>, includingOngoing: Bool = false) {
        mutate {
            let old = self.entries.count
            self.entries.removeAll { accounts.contains($0.account) && (includingOngoing || $0.status != .ongoing) }
            return old != self.entries.count
        }
    }
    private func index(_ account: String, _ peer: String, _ sid: String) -> Int? {
        entries.firstIndex { $0.account == account && $0.peer == peer && $0.sessionID == sid }
    }
}
