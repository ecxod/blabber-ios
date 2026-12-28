import UIKit

/// The wire fallback stays in the attachment model, not in the visible editor.
/// Serializing the draft restores it for existing send, encryption and draft paths.
enum MessageQuoteComposer {
    static func serialize(_ text: NSAttributedString) -> String {
        let source = text.string as NSString
        var result = ""
        var cursor = 0
        while cursor < source.length {
            let range = source.range(of: "\u{fffc}", range: NSRange(location: cursor, length: source.length - cursor))
            guard range.location != NSNotFound else { break }
            result += source.substring(with: NSRange(location: cursor, length: range.location - cursor))
            if let quote = text.attribute(.attachment, at: range.location, effectiveRange: nil) as? QuoteTextAttachment {
                if !result.isEmpty && !result.hasSuffix("\n") { result += "\n" }
                result += quote.fallback
                let next = range.location + 1
                if next < source.length && source.substring(with: NSRange(location: next, length: 1)) != "\n" { result += "\n" }
            } else {
                result += "\u{fffc}"
            }
            cursor = range.location + 1
        }
        result += source.substring(from: cursor)
        return result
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
    private var conversation: ConversationKey?
    private var token = UUID()
    override class var supportsSecureCoding: Bool { true }
    var onChange: (() -> Void)?

    init(quote: MessageQuote.MediaQuote, fallback: String, width: CGFloat, traits: UITraitCollection, conversation: ConversationKey?) {
        self.quote = quote; self.fallback = fallback; self.traits = traits; self.conversation = conversation
        super.init(data: nil, ofType: nil)
        bounds = CGRect(x: 0, y: -4, width: width, height: 76)
        render()
        observeChanges()
        refresh()
    }
    @objc private func refresh() {
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.refresh() }; return }
        token = UUID(); let identity = token
        operation?.cancel(); preview = nil; render(); onChange?()
        guard let conversation = conversation else { return }
        DBChatHistoryStore.instance.resolveQuotedAttachment(quote.reference, in: conversation) { [weak self] item in
            guard let self = self, self.token == identity, let item = item, case .attachment(_, let appendix) = item.payload,
                  let file = DownloadStore.instance.url(for: "\(item.id)") else { return }
            let kind = AttachmentMediaKind.detect(mimeType: appendix.mimetype, filename: appendix.filename ?? file.lastPathComponent)
            self.operation = AttachmentPreviewLoader.shared.load(url: file, kind: kind) { [weak self] preview in
                guard let self = self, self.token == identity else { return }
                self.preview = preview; self.render(); self.onChange?()
            }
        }
    }
    required init?(coder: NSCoder) {
        guard let fallback = coder.decodeObject(of: NSString.self, forKey: "quoteFallback") as String?,
              let quote = MessageQuote.media(in: fallback).first else { return nil }
        self.fallback = fallback; self.quote = quote
        // NSTextAttachment.init(coder:) dynamically calls init(data:ofType:),
        // which cannot initialize this subclass's required quote metadata.
        super.init(data: nil, ofType: nil)
        let width = coder.decodeDouble(forKey: "quoteWidth")
        bounds = CGRect(x: 0, y: -4, width: width.isFinite ? max(80, min(260, width)) : 240, height: 76)
        observeChanges()
        render()
    }
    private func observeChanges() {
        for name in [DownloadStore.FILE_AVAILABLE, DBChatHistoryStore.MESSAGE_UPDATED, DBChatHistoryStore.MESSAGE_REMOVED] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
    }
    func bind(to conversation: ConversationKey?) {
        guard self.conversation?.account.stringValue != conversation?.account.stringValue || self.conversation?.jid.stringValue != conversation?.jid.stringValue else { return }
        self.conversation = conversation
        refresh()
    }
    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(fallback, forKey: "quoteFallback")
        coder.encode(Double(bounds.width), forKey: "quoteWidth")
    }
    deinit { NotificationCenter.default.removeObserver(self); operation?.cancel() }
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
