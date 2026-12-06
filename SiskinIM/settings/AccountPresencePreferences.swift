import Foundation
import Martin

/// Per-account presence overrides. The existing active flag controls offline.
enum AccountPresencePreferences {
    static let changed = Notification.Name("BlabberAccountPresenceChanged")
    enum Availability: String, Codable, CaseIterable {
        case appDefault, online, chat, away, xa, dnd, offline
        var title: String {
            switch self {
            case .appDefault: return NSLocalizedString("Use app default", comment: "account presence")
            case .online: return NSLocalizedString("Online", comment: "")
            case .chat: return NSLocalizedString("Free for chat", comment: "account presence")
            case .away: return NSLocalizedString("Away", comment: "")
            case .xa: return NSLocalizedString("Extended away", comment: "account presence")
            case .dnd: return NSLocalizedString("Do not disturb", comment: "account presence")
            case .offline: return NSLocalizedString("Offline", comment: "")
            }
        }
        var show: Presence.Show? {
            switch self {
            case .online: return .online
            case .chat: return .chat
            case .away: return .away
            case .xa: return .xa
            case .dnd: return .dnd
            case .appDefault, .offline: return nil
            }
        }
    }
    struct Value: Codable { var availability: Availability = .appDefault; var message: String? }
    static func value(account: BareJID, storage: UserDefaults = .standard) -> Value {
        guard let data = storage.data(forKey: "blabber.presence." + account.stringValue), let value = try? JSONDecoder().decode(Value.self, from: data) else { return Value() }
        return value
    }
    static func set(_ value: Value, account: BareJID, storage: UserDefaults = .standard) {
        guard (value.message?.utf8.count ?? 0) <= 4096, let data = try? JSONEncoder().encode(value) else { return }
        storage.set(data, forKey: "blabber.presence." + account.stringValue)
        NotificationCenter.default.post(name: changed, object: nil, userInfo: ["account": account.stringValue])
    }
}
