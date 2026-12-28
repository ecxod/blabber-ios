import UIKit

/// The wire fallback stays in the attachment model, not in the visible editor.
/// Serializing the draft restores it for existing send, encryption and draft paths.
enum MessageQuoteComposer {
    static func serialize(_ text: NSAttributedString) -> String {
        let result = NSMutableString(string: text.string)
        var replacements: [(NSRange, String)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let quote = value as? QuoteTextAttachment { replacements.append((range, quote.fallback)) }
        }
        for (range, value) in replacements.reversed() { result.replaceCharacters(in: range, with: value) }
        return result as String
    }
    static func attributedText(_ text: String, in input: UITextView, conversation: ConversationKey?) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: input.font ?? UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label])
        for block in MessageQuote.mediaBlocks(in: text).reversed() {
            let attachment = QuoteTextAttachment(quote: block.quote, fallback: (text as NSString).substring(with: block.range), width: max(80, min(260, input.bounds.width - 26)), traits: input.traitCollection, conversation: conversation)
            attachment.onChange = { [weak input] in
                guard let input = input else { return }
                input.layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: input.textStorage.length))
                input.setNeedsDisplay()
            }
            result.replaceCharacters(in: block.range, with: NSAttributedString(attachment: attachment))
        }
        return result
    }
}

final class QuoteTextAttachment: NSTextAttachment, ComposerResizableAttachment {
    let fallback: String
    private let quote: MessageQuote.MediaQuote
    private var operation: Operation?
    private var preview: AttachmentPreviewLoader.Preview?
    private var traits = UITraitCollection.current
    var onChange: (() -> Void)?

    init(quote: MessageQuote.MediaQuote, fallback: String, width: CGFloat, traits: UITraitCollection, conversation: ConversationKey?) {
        self.quote = quote; self.fallback = fallback; self.traits = traits
        super.init(data: nil, ofType: nil)
        bounds = CGRect(x: 0, y: -4, width: width, height: 76)
        render()
        guard let conversation = conversation else { return }
        DBChatHistoryStore.instance.resolveQuotedAttachment(quote.reference, in: conversation) { [weak self] item in
            guard let self = self, let item = item, case .attachment(_, let appendix) = item.payload,
                  let file = DownloadStore.instance.url(for: "\(item.id)") else { return }
            let kind = AttachmentMediaKind.detect(mimeType: appendix.mimetype, filename: appendix.filename ?? file.lastPathComponent)
            self.operation = AttachmentPreviewLoader.shared.load(url: file, kind: kind) { [weak self] preview in
                guard let self = self else { return }
                self.preview = preview; self.render(); self.onChange?()
            }
        }
    }
    required init?(coder: NSCoder) {
        guard let fallback = coder.decodeObject(of: NSString.self, forKey: "quoteFallback") as String?,
              let quote = MessageQuote.media(in: fallback).first else { return nil }
        self.fallback = fallback; self.quote = quote
        super.init(coder: coder)
        render()
    }
    override func encode(with coder: NSCoder) { super.encode(with: coder); coder.encode(fallback, forKey: "quoteFallback") }
    deinit { operation?.cancel() }
    func resize(width: CGFloat) {
        let width = max(80, min(260, width - 26))
        guard abs(bounds.width - width) > 0.5 else { return }
        bounds.size.width = width; render()
    }
    func updateAppearance(_ traits: UITraitCollection) {
        self.traits = traits; render(); onChange?()
    }
    private func render() {
        let size = CGSize(width: max(80, bounds.width), height: 76)
        traits.performAsCurrent {
        image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.secondarySystemBackground.setFill(); context.fill(CGRect(origin: .zero, size: size))
            UIColor.systemOrange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 3, height: 76))
            let thumb = CGRect(x: 9, y: 10, width: 52, height: 52)
            if let cgImage = preview?.image {
                let thumbnail = UIImage(cgImage: cgImage)
                let scale = max(thumb.width / thumbnail.size.width, thumb.height / thumbnail.size.height)
                let target = CGRect(x: thumb.midX - thumbnail.size.width * scale / 2, y: thumb.midY - thumbnail.size.height * scale / 2, width: thumbnail.size.width * scale, height: thumbnail.size.height * scale)
                context.cgContext.saveGState(); UIBezierPath(roundedRect: thumb, cornerRadius: 6).addClip()
                thumbnail.draw(in: target); context.cgContext.restoreGState()
            }
            else { BlabberIconStyle.image(systemName: quote.reference.kind == "audio" ? "waveform" : "photo")?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal).draw(in: thumb.insetBy(dx: 8, dy: 8)) }
            let labelRect = CGRect(x: 68, y: 8, width: max(1, size.width - 76), height: 36)
            (quote.label as NSString).draw(with: labelRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.label], context: nil)
            if quote.reference.kind == "audio" {
                let values = preview?.waveform ?? [Float](repeating: 0.06, count: 24)
                let width = max(1, size.width - 76) / CGFloat(values.count)
                UIColor.secondaryLabel.setStroke()
                for (index, value) in values.enumerated() {
                    let x = 68 + (CGFloat(index) + 0.5) * width
                    let height = max(2, CGFloat(value) * 22)
                    let path = UIBezierPath(); path.lineWidth = 1.5
                    path.move(to: CGPoint(x: x, y: 57 - height / 2)); path.addLine(to: CGPoint(x: x, y: 57 + height / 2)); path.stroke()
                }
            }
        }
        }
    }
}
