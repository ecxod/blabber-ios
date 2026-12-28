import UIKit

/// A read-only local thumbnail/waveform. Never fetches remote media or starts audio.
final class QuotedAttachmentPreviewView: UIView {
    private let image = UIImageView()
    private let title = UILabel()
    private let waveform = QuoteWaveformView()
    private var operation: Operation?
    private var token = UUID()

    init(quote: MessageQuote.MediaQuote, conversation: ConversationKey) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        accessibilityIdentifier = "quotedAttachmentPreview"
        backgroundColor = UIColor.secondaryLabel.withAlphaComponent(0.10)
        layer.cornerRadius = 8
        let stripe = UIView(); stripe.backgroundColor = .systemOrange
        for view in [stripe, image, title, waveform] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        title.text = quote.label
        title.font = .preferredFont(forTextStyle: .caption1)
        title.textColor = .label
        title.numberOfLines = 2
        image.contentMode = .scaleAspectFit
        image.clipsToBounds = true
        image.layer.cornerRadius = 6
        image.tintColor = .secondaryLabel
        image.image = BlabberIconStyle.image(systemName: quote.reference.kind == "audio" ? "waveform" : "photo")
        image.accessibilityIdentifier = "quotedMediaThumbnail"
        waveform.isHidden = quote.reference.kind != "audio"
        waveform.accessibilityIdentifier = "quotedAudioWaveform"
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 76),
            stripe.leadingAnchor.constraint(equalTo: leadingAnchor), stripe.topAnchor.constraint(equalTo: topAnchor),
            stripe.bottomAnchor.constraint(equalTo: bottomAnchor), stripe.widthAnchor.constraint(equalToConstant: 3),
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 56), image.heightAnchor.constraint(equalToConstant: 56),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 10), title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            waveform.leadingAnchor.constraint(equalTo: title.leadingAnchor), waveform.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            waveform.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 3), waveform.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
        isAccessibilityElement = true
        accessibilityLabel = NSLocalizedString("Quoted attachment", comment: "quoted media accessibility") + ": " + quote.label
        let identity = token
        DBChatHistoryStore.instance.resolveQuotedAttachment(quote.reference, in: conversation) { [weak self] item in
            guard let self = self, self.token == identity, let item = item,
                  case .attachment(_, let appendix) = item.payload,
                  let file = DownloadStore.instance.url(for: "\(item.id)") else { return }
            let kind = AttachmentMediaKind.detect(mimeType: appendix.mimetype, filename: appendix.filename ?? file.lastPathComponent)
            self.operation = AttachmentPreviewLoader.shared.load(url: file, kind: kind) { [weak self] preview in
                guard let self = self, self.token == identity else { return }
                if let cgImage = preview?.image { self.image.image = UIImage(cgImage: cgImage); self.image.contentMode = .scaleAspectFill }
                self.waveform.samples = preview?.waveform ?? []
            }
        }
    }
    required init?(coder: NSCoder) { return nil }
    deinit { operation?.cancel() }
    func cancel() { token = UUID(); operation?.cancel() }
}

final class QuoteWaveformView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isOpaque = false
    }
    required init?(coder: NSCoder) { return nil }
    var samples: [Float] = [] { didSet { setNeedsDisplay() } }
    override func draw(_ rect: CGRect) {
        let values = samples.isEmpty ? [Float](repeating: 0.06, count: 32) : samples
        let spacing = rect.width / CGFloat(values.count)
        UIColor.secondaryLabel.setStroke()
        for (index, value) in values.enumerated() {
            let x = (CGFloat(index) + 0.5) * spacing
            let height = max(2, CGFloat(value) * rect.height)
            let path = UIBezierPath()
            path.lineWidth = max(1, min(2, spacing * 0.5)); path.lineCapStyle = .round
            path.move(to: CGPoint(x: x, y: rect.midY - height / 2)); path.addLine(to: CGPoint(x: x, y: rect.midY + height / 2))
            path.stroke()
        }
    }
}

final class QuotedMessagePreviewList: UIStackView {
    private var content = ""
    private var context = ""
    private var quotes: [MessageQuote.MediaQuote] = []
    private var conversation: ConversationKey?
    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical; spacing = 4; translatesAutoresizingMaskIntoConstraints = false; isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: DownloadStore.FILE_AVAILABLE, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: DBChatHistoryStore.MESSAGE_UPDATED, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: DBChatHistoryStore.MESSAGE_REMOVED, object: nil)
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self) }
    func set(text: String, conversation: ConversationKey?, limit: Int = 4) {
        let key = conversation.map { $0.account.stringValue + "|" + $0.jid.stringValue } ?? ""
        guard content != text || context != key else { return }
        content = text; context = key; self.conversation = conversation
        quotes = Array(MessageQuote.media(in: text).suffix(limit))
        refresh()
    }
    @objc private func refresh() {
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.refresh() }; return }
        for view in arrangedSubviews {
            (view as? QuotedAttachmentPreviewView)?.cancel()
            removeArrangedSubview(view); view.removeFromSuperview()
        }
        guard let conversation = conversation else { isHidden = true; return }
        for quote in quotes { addArrangedSubview(QuotedAttachmentPreviewView(quote: quote, conversation: conversation)) }
        isHidden = quotes.isEmpty
    }
}
