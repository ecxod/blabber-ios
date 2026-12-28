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

protocol ConversationKey { }
enum MessageQuoteComposer {
    static func serialize(_ text: NSAttributedString) -> String { text.string }
    static func attributedText(_ text: String, in input: UITextView, conversation: ConversationKey?) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: input.font ?? UIFont.preferredFont(forTextStyle: .body)])
    }
}

final class QuoteTextAttachment: NSTextAttachment {
    func updateAppearance(_ traits: UITraitCollection) { }
    func bind(to conversation: ConversationKey?) { }
}
