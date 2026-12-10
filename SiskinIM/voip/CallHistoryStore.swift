import Foundation

/// Call metadata cached locally and synchronized only with the account owner’s private PEP node.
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
        var originDevice: String?
        var duration: TimeInterval? {
            guard let start = connectedAt, let end = endedAt else { return nil }
            return max(0, end.timeIntervalSince(start))
        }
    }
    struct SyncRecord: Codable, Equatable {
        enum Kind: String, Codable { case upsert, delete, clear, read }
        let id: UUID
        let account: String
        let kind: Kind
        let at: Date
        var peer: String?
        var sessionID: String?
        var entry: Entry?
        var activeSessions: [String]?
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }
    private struct Archive: Codable {
        var version = 1
        var entries: [Entry]
        var records: [SyncRecord]
        var pending: Set<UUID>
        var deviceID: String
    }
    private static let installationID: String = {
        let key = "blabber.call-history.device"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: key)
        return value
    }()
    static let changed = Notification.Name("BlabberCallHistoryChanged")
    static let shared = CallHistoryStore(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Calls/history.json"))
    private let file: URL
    private let lock = NSRecursiveLock()
    private var entries: [Entry]
    private var records: [SyncRecord] = []
    private var pending: Set<UUID> = []
    private var deviceID: String
    private var loadFailed = false
    private var saveFailed = false
    var storageUnavailable: Bool { lock.lock(); defer { lock.unlock() }; return saveFailed }

    init(file: URL, deviceID: String? = nil) {
        self.file = file
        self.deviceID = deviceID ?? Self.installationID
        do {
            let data = try Data(contentsOf: file)
            if let archive = try? JSONDecoder().decode(Archive.self, from: data), archive.version == 1 {
                entries = archive.entries; records = archive.records; pending = archive.pending
            } else {
                entries = try JSONDecoder().decode([Entry].self, from: data)
                // Migrate old, local-only history without discarding it.
                for i in entries.indices { entries[i].originDevice = self.deviceID }
                for item in entries {
                    let record = SyncRecord(id: UUID(), account: item.account, kind: .upsert, at: item.endedAt ?? item.startedAt, entry: item)
                    records.append(record); pending.insert(record.id)
                }
            }
        } catch {
            entries = []
            loadFailed = FileManager.default.fileExists(atPath: file.path)
            saveFailed = loadFailed
        }
        var recovered = false
        for i in entries.indices where entries[i].status == .ongoing && (entries[i].originDevice == nil || entries[i].originDevice == self.deviceID) {
            entries[i].status = entries[i].connectedAt != nil ? .interrupted : (entries[i].direction == .incoming ? .missed : .failed)
            entries[i].unread = entries[i].status == .missed
            appendUpdate(entries[i])
            recovered = true
        }
        if recovered || !pending.isEmpty { persist() }
    }
    private func persist() {
        guard !loadFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try JSONEncoder().encode(Archive(entries: entries, records: records, pending: pending, deviceID: deviceID)).write(to: file, options: options)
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
        return entries.filter { accounts.contains($0.account) && !suppressed($0) }.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
    }
    func begin(id: UUID, account: String, peer: String, sessionID: String, incoming: Bool, video: Bool, at date: Date = Date()) {
        mutate {
            guard !self.entries.contains(where: { $0.account == account && $0.peer == peer && $0.sessionID == sessionID }) else { return false }
            self.entries.append(Entry(id: id, account: account, peer: peer, sessionID: sessionID, direction: incoming ? .incoming : .outgoing, video: video, startedAt: date, status: .ongoing, unread: false, originDevice: self.deviceID))
            self.appendUpdate(self.entries.last!)
            return true
        }
    }
    func connected(account: String, peer: String, sessionID: String, at date: Date = Date()) {
        mutate {
            guard let i = self.index(account, peer, sessionID), self.entries[i].status == .ongoing, self.entries[i].connectedAt == nil else { return false }
            self.entries[i].originDevice = self.deviceID
            self.entries[i].connectedAt = max(self.entries[i].startedAt, date)
            self.appendUpdate(self.entries[i])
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
            self.entries[i].originDevice = self.deviceID
            self.entries[i].status = status
            self.entries[i].endedAt = max(item.connectedAt ?? item.startedAt, date)
            self.entries[i].unread = status == .missed
            self.appendUpdate(self.entries[i])
            return true
        }
    }
    /// A delayed notification must never overwrite a call already answered here.
    func missed(account: String, peer: String, sessionID: String, video: Bool, at date: Date) {
        mutate {
            guard self.index(account, peer, sessionID) == nil else { return false }
            self.entries.append(Entry(id: UUID(), account: account, peer: peer, sessionID: sessionID, direction: .incoming, video: video, startedAt: date, endedAt: date, status: .missed, unread: true, originDevice: self.deviceID))
            self.appendUpdate(self.entries.last!)
            return true
        }
    }
    func markRead(accounts: Set<String>) {
        mutate {
            var changed = false
            for i in self.entries.indices where accounts.contains(self.entries[i].account) && self.entries[i].unread && !self.suppressed(self.entries[i]) {
                self.entries[i].unread = false
                let item = self.entries[i]
                self.append(SyncRecord(id: UUID(), account: item.account, kind: .read, at: Date(), peer: item.peer, sessionID: item.sessionID))
                changed = true
            }
            return changed
        }
    }
    func remove(id: UUID, account: String) {
        mutate {
            guard let item = self.entries.first(where: { $0.id == id && $0.account == account && $0.status != .ongoing }), !self.suppressed(item) else { return false }
            self.append(SyncRecord(id: UUID(), account: account, kind: .delete, at: Date(), peer: item.peer, sessionID: item.sessionID))
            return true
        }
    }
    func clear(accounts: Set<String>, includingOngoing: Bool = false) {
        if includingOngoing { forgetLocal(accounts: accounts); return }
        mutate {
            for account in accounts {
                let active = self.entries.filter { $0.account == account && $0.status == .ongoing }.map { $0.peer + "\n" + $0.sessionID }
                self.append(SyncRecord(id: UUID(), account: account, kind: .clear, at: Date(), activeSessions: active))
            }
            return !accounts.isEmpty
        }
    }
    /// Removing a login from this phone must never delete its server history.
    func forgetLocal(accounts: Set<String>) {
        mutate {
            self.entries.removeAll { accounts.contains($0.account) }
            let removed = Set(self.records.filter { accounts.contains($0.account) }.map { $0.id })
            self.records.removeAll { accounts.contains($0.account) }
            self.pending.subtract(removed)
            return true
        }
    }
    func pendingRecords(account: String) -> [SyncRecord] {
        lock.lock(); defer { lock.unlock() }
        // Do not upload if the durable local queue could not be saved.
        guard !saveFailed else { return [] }
        return records.filter { $0.account == account && pending.contains($0.id) }
    }
    /// Reconcile against a complete server snapshot, including after server storage loss.
    func reconcile(serverIDs: Set<UUID>, account: String) {
        mutate {
            let missing = Set(self.records.filter { $0.account == account && !serverIDs.contains($0.id) }.map { $0.id })
            let old = self.pending
            self.pending.formUnion(missing)
            return old != self.pending
        }
    }
    func acknowledge(_ id: UUID, account: String) {
        mutate {
            guard self.records.contains(where: { $0.id == id && $0.account == account }) else { return false }
            return self.pending.remove(id) != nil
        }
    }
    private func append(_ record: SyncRecord) { records.append(record); pending.insert(record.id) }
    private func appendUpdate(_ item: Entry) {
        append(SyncRecord(id: UUID(), account: item.account, kind: .upsert, at: Date(), entry: item))
    }
    private func suppressed(_ item: Entry) -> Bool {
        guard item.status != .ongoing else { return false }
        return records.contains { record in
            guard record.account == item.account else { return false }
            if record.kind == .delete { return record.peer == item.peer && record.sessionID == item.sessionID }
            return record.kind == .clear && !(record.activeSessions ?? []).contains(item.peer + "\n" + item.sessionID) && (item.endedAt ?? item.startedAt) <= record.at
        }
    }
    private func wasRead(_ item: Entry) -> Bool {
        records.contains { $0.account == item.account && $0.kind == .read && $0.peer == item.peer && $0.sessionID == item.sessionID }
    }
    static func valid(_ record: SyncRecord, account: String) -> Bool {
        func validText(_ s: String?) -> Bool { guard let s = s else { return false }; return !s.isEmpty && s.utf8.count <= 1024 && !s.unicodeScalars.contains { $0.value < 32 } }
        // Bound server-supplied dates before formatting or converting durations to Int.
        func validDate(_ date: Date) -> Bool {
            date.timeIntervalSince1970.isFinite && (0...253402300799).contains(date.timeIntervalSince1970)
        }
        guard record.account == account, validText(account), validDate(record.at) else { return false }
        switch record.kind {
        case .clear: return record.entry == nil && record.peer == nil && record.sessionID == nil && (record.activeSessions?.count ?? 0) <= 64 && (record.activeSessions ?? []).allSatisfy { $0.utf8.count <= 2049 }
        case .read, .delete: return record.entry == nil && validText(record.peer) && validText(record.sessionID)
        case .upsert:
            guard let item = record.entry, item.account == account, validText(item.peer), validText(item.sessionID),
                  validDate(item.startedAt),
                  item.connectedAt.map({ validDate($0) && $0 >= item.startedAt }) ?? true,
                  item.endedAt.map({ validDate($0) && $0 >= (item.connectedAt ?? item.startedAt) }) ?? true,
                  (item.originDevice?.utf8.count ?? 0) <= 128 else { return false }
            return (item.status != .completed || item.connectedAt != nil && item.endedAt != nil) && (item.status != .ongoing || item.endedAt == nil)
        }
    }
    /// Immutable event IDs avoid last-writer-wins loss when several devices are offline.
    @discardableResult func merge(_ incoming: [SyncRecord], account: String) -> Bool {
        guard incoming.allSatisfy({ Self.valid($0, account: account) }) else { return false }
        mutate {
            var changed = false
            var known = Set(self.records.map { $0.id })
            for record in incoming where known.insert(record.id).inserted {
                self.records.append(record); changed = true
                if let item = record.entry {
                    if let i = self.index(account, item.peer, item.sessionID) { self.entries[i] = Self.merged(self.entries[i], item) }
                    else { self.entries.append(item) }
                }
            }
            if changed {
                for i in self.entries.indices where self.wasRead(self.entries[i]) { self.entries[i].unread = false }
            }
            return changed
        }
        return true
    }
    private static func merged(_ a: Entry, _ b: Entry) -> Entry {
        func rank(_ e: Entry) -> Int {
            switch e.status {
            case .completed: return 100
            case .interrupted: return e.connectedAt != nil ? 90 : 35
            case .ongoing: return e.connectedAt != nil ? 80 : 10
            case .answeredElsewhere: return 70
            case .declined: return 60
            case .failed: return 50
            case .cancelled: return 40
            case .missed: return 30
            }
        }
        let aKey = "\(a.endedAt?.timeIntervalSince1970 ?? 0):\(a.connectedAt?.timeIntervalSince1970 ?? 0):\(a.originDevice ?? ""):isVideo=\(a.video):started=\(a.startedAt.timeIntervalSince1970):id=\(a.id.uuidString)"
        let bKey = "\(b.endedAt?.timeIntervalSince1970 ?? 0):\(b.connectedAt?.timeIntervalSince1970 ?? 0):\(b.originDevice ?? ""):isVideo=\(b.video):started=\(b.startedAt.timeIntervalSince1970):id=\(b.id.uuidString)"
        var result = rank(a) == rank(b) ? (aKey >= bKey ? a : b) : (rank(a) > rank(b) ? a : b)
        // A call has one account/peer/session identity, independent of CallKit UUIDs.
        result.unread = result.status == .missed && (a.unread || b.unread)
        return result
    }
    private func index(_ account: String, _ peer: String, _ sid: String) -> Int? {
        entries.firstIndex { $0.account == account && $0.peer == peer && $0.sessionID == sid }
    }
}
