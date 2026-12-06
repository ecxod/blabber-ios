import Foundation
import Martin

/// Keep unsent text in the account-scoped draft, not as a permanent error bubble.
enum TransientSendFailure {
    static let changed = Notification.Name("BlabberTransientSendFailure")
    static func report(account: BareJID, jid: BareJID, text: String, error: Error, afterSaving: (() -> Void)? = nil) {
        DBChatStore.instance.preserveFailedDraft(text, for: account, with: jid) { draft in
            if draft != nil { afterSaving?() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                NotificationCenter.default.post(name: changed, object: error, userInfo: ["account": account.stringValue, "jid": jid.stringValue, "draft": draft ?? text])
            }
        }
    }
}
