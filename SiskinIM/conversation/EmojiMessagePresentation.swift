import UIKit

/// Shared by the real message cell and the UIKit layout checks.
enum EmojiMessagePresentation {
    static func text(for message: String) -> NSAttributedString? {
        guard let emoji = EmojiCatalog.shared?.singleEmoji(in: message) else { return nil }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 80), maximumPointSize: 112)
        return NSAttributedString(string: emoji, attributes: [.font: font, .paragraphStyle: paragraph,
            .foregroundColor: UIColor(named: "chatMessageText") ?? UIColor.label])
    }
}
