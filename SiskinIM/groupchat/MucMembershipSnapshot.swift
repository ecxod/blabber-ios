import Foundation

/// Never install partial lists or an older reply after a ban/membership change.
final class MucMembershipSnapshot {
    private let lock = NSLock()
    private var revision = UUID()
    private var stored: [String]?
    var values: [String]? { lock.lock(); defer { lock.unlock() }; return stored }
    func matches(_ recipients: [String]) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let stored = stored else { return false }
        return Set(stored) == Set(recipients)
    }
    @discardableResult
    func invalidate() -> UUID {
        lock.lock(); defer { lock.unlock() }
        revision = UUID(); stored = nil
        return revision
    }
    func commit(_ request: UUID, lists: [[String]], account: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard request == revision, lists.count == 3 else { return false }
        let values = Set(lists.flatMap { $0 })
        guard values.contains(account) else { return false }
        stored = values.sorted()
        return true
    }
}
