// Isolate the production composer from account, upload and formatting services.
// UIKit, the input bar, its text view, TextKit layout and recorder state are real.
import UIKit
import Combine

@propertyWrapper struct FixtureSetting<Value> {
    let projectedValue: CurrentValueSubject<Value, Never>
    var wrappedValue: Value {
        get { projectedValue.value }
        nonmutating set { projectedValue.send(newValue) }
    }
    init(wrappedValue: Value) { projectedValue = CurrentValueSubject(wrappedValue) }
}
final class Settings {
    @FixtureSetting static var showSendButton = true
    static let enableMarkdownFormatting = false
}
enum Markdown {
    static func font(withTextStyle style: UIFont.TextStyle, andTraits traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        UIFont.preferredFont(forTextStyle: style)
    }
    static func applyStyling(attributedString: NSMutableAttributedString, defTextStyle: UIFont.TextStyle, showEmoticons: Bool) { }
}
enum ChatEncryption { case none }
struct ChatAttachmentAppendix {
    enum State { case downloaded }
    var preparedEncryption = ChatEncryption.none
    var filename: String?
    var filesize: Int?
    var mimetype: String?
    var state = State.downloaded
}
enum FixtureShareResult { case success(URL, Int, String); case failure(Error) }
class BaseChatViewController: UIViewController {
    let selectedEncryption = ChatEncryption.none
    func share(filename: String, url: URL, mimeType: String, encryption: ChatEncryption, completion: (FixtureShareResult) -> Void) { fatalError("No uploads in composer checks") }
    func sendAttachment(originalUrl: URL?, uploadedUrl: String, appendix: ChatAttachmentAppendix, completionHandler: () -> Void) { fatalError("No uploads in composer checks") }
    func showAlert(shareError: Error) { fatalError("No uploads in composer checks") }
}

struct FixtureJID { let stringValue: String }
protocol ConversationKey { var account: FixtureJID { get }; var jid: FixtureJID { get } }
struct FixtureConversation: ConversationKey {
    let account: FixtureJID; let jid: FixtureJID
    init(account: String = "alice@example.test", jid: String = "bob@example.test") {
        self.account = FixtureJID(stringValue: account); self.jid = FixtureJID(stringValue: jid)
    }
}
enum ConversationEntryPayload { case attachment(String, ChatAttachmentAppendix) }
struct ConversationEntry { let id: Int; let payload: ConversationEntryPayload }
final class DBChatHistoryStore {
    static let instance = DBChatHistoryStore()
    static let MESSAGE_UPDATED = Notification.Name("FixtureMessageUpdated")
    static let MESSAGE_REMOVED = Notification.Name("FixtureMessageRemoved")
    var rows: [String: ConversationEntry] = [:]
    func resolveQuotedAttachment(_ reference: MessageQuote.MediaReference, in conversation: ConversationKey, completion: @escaping (ConversationEntry?) -> Void) {
        let match = conversation.account.stringValue == "alice@example.test" && conversation.jid.stringValue == "bob@example.test" ? rows[reference.id] : nil
        DispatchQueue.main.async { completion(match) }
    }
}
final class DownloadStore {
    static let instance = DownloadStore()
    static let FILE_AVAILABLE = Notification.Name("FixtureFileAvailable")
    var files: [String: URL] = [:]
    func url(for id: String) -> URL? { files[id] }
}
