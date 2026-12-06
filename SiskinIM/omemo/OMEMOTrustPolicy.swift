import Foundation

/// Automatically accepted (undecided) and explicitly confirmed keys remain
/// distinct. Switching off blind trust immediately excludes undecided keys.
enum OMEMOTrustPolicy {
    static var blindTrust: Bool {
        get { UserDefaults.standard.object(forKey: "blabber.omemo.blindTrust") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "blabber.omemo.blindTrust") }
    }
    static func accepts(status: Int, blind: Bool = blindTrust) -> Bool {
        switch status {
        case 2, 3, 4, 5: return true // explicitly trusted or verified
        case 0, 1: return blind     // accepted automatically, never verified
        default: return false      // compromised or invalid
        }
    }
    static func covers(required: [Int32], available: [Int32]) -> Bool {
        var counts: [Int32: Int] = [:]
        for id in available { counts[id, default: 0] += 1 }
        for id in required {
            guard (counts[id] ?? 0) > 0 else { return false }
            counts[id, default: 0] -= 1
        }
        return true
    }
    static func activeStatuses(blind: Bool = blindTrust) -> [Int] { blind ? [0, 2, 4] : [2, 4] }
}
