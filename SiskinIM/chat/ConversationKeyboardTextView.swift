import UIKit
import CryptoKit

/// UIKit remembers the user's keyboard language/layout for this stable context.
/// Do not force textInputMode: that would override the user's globe-key choice.
final class ConversationKeyboardTextView: UITextView {
    private var conversationContext: String?

    override var textInputContextIdentifier: String? { conversationContext }

    func setConversation(account: String, peer: String) {
        // Include the account and peer without putting either JID into the key.
        let value = "\(account.utf8.count):\(account)\(peer.utf8.count):\(peer)"
        let digest = SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
        let context = "blabber.chat-keyboard." + digest
        guard context != conversationContext else { return }
        let wasEditing = isFirstResponder
        if wasEditing { resignFirstResponder() }
        conversationContext = context
        if wasEditing { becomeFirstResponder() }
    }
}
