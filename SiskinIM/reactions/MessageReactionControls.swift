import UIKit

/// The visible capsule is compact; its enclosing button keeps a 44pt target.
final class MessageReactionBadge: UIButton {
    private let capsule = UIView()
    private let summary = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        capsule.isUserInteractionEnabled = false
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.backgroundColor = .secondarySystemGroupedBackground
        capsule.layer.cornerRadius = 14
        capsule.layer.borderWidth = 1
        summary.translatesAutoresizingMaskIntoConstraints = false
        summary.font = .preferredFont(forTextStyle: .body)
        summary.adjustsFontForContentSizeCategory = true
        summary.textColor = .label
        summary.textAlignment = .right
        summary.lineBreakMode = .byTruncatingTail
        addSubview(capsule); capsule.addSubview(summary)
        NSLayoutConstraint.activate([
            capsule.leftAnchor.constraint(equalTo: leftAnchor),
            capsule.rightAnchor.constraint(equalTo: rightAnchor),
            capsule.centerYAnchor.constraint(equalTo: centerYAnchor),
            summary.leftAnchor.constraint(equalTo: capsule.leftAnchor, constant: 8),
            summary.rightAnchor.constraint(equalTo: capsule.rightAnchor, constant: -8),
            summary.topAnchor.constraint(equalTo: capsule.topAnchor, constant: 3),
            summary.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -3)
        ])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        isAccessibilityElement = true
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var intrinsicContentSize: CGSize {
        CGSize(width: summary.intrinsicContentSize.width + 16, height: max(44, summary.intrinsicContentSize.height + 16))
    }
    func setSummary(_ text: String, mine: Bool) {
        summary.text = text
        isSelected = mine
        refreshBorder()
        invalidateIntrinsicContentSize()
    }
    private func refreshBorder() {
        capsule.layer.borderColor = (isSelected ? UIColor.systemGreen : UIColor.separator).resolvedColor(with: traitCollection).cgColor
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshBorder()
    }
}

/// One horizontal strip, scrollable for small screens and larger text sizes.
final class MessageReactionStrip: UIView {
    let more = UIButton(type: .system)
    private(set) var emojiButtons: [UIButton] = []
    var onEmoji: ((String) -> Void)?
    init(emojis: [String], compact: Bool = false) {
        super.init(frame: .zero)
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsHorizontalScrollIndicator = true
        let row = UIStackView()
        row.axis = .horizontal; row.spacing = compact ? 0 : 2
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row); addSubview(scroll)
        for emoji in emojis {
            let button = UIButton(type: .system)
            button.setTitle(emoji, for: .normal)
            button.titleLabel?.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 28))
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.accessibilityLabel = emoji
            button.layer.cornerRadius = 14
            button.addTarget(self, action: #selector(selectedEmoji(_:)), for: .touchUpInside)
            row.addArrangedSubview(button); emojiButtons.append(button)
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: compact ? 44 : 46).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        if compact {
            row.distribution = .fillEqually
            row.widthAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor).isActive = true
        }
        more.translatesAutoresizingMaskIntoConstraints = false
        more.setImage(UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)), for: .normal)
        more.accessibilityLabel = NSLocalizedString("Choose another emoji…", comment: "reaction options")
        more.accessibilityIdentifier = "reactionChooseMoreEmoji"
        addSubview(more)
        let inset: CGFloat = compact ? 0 : 8
        NSLayoutConstraint.activate([
            scroll.leftAnchor.constraint(equalTo: leftAnchor, constant: inset),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            scroll.rightAnchor.constraint(equalTo: more.leftAnchor, constant: compact ? 0 : -2),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            more.rightAnchor.constraint(equalTo: rightAnchor, constant: -inset),
            more.centerYAnchor.constraint(equalTo: centerYAnchor),
            more.widthAnchor.constraint(equalToConstant: 44),
            more.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func update(selected: [String], enabled: Bool = true) {
        for button in emojiButtons {
            button.isSelected = selected.contains(button.title(for: .normal) ?? "")
            button.backgroundColor = button.isSelected ? .tertiarySystemFill : .clear
            button.accessibilityTraits = button.isSelected ? [.button, .selected] : .button
            button.isEnabled = enabled
        }
        more.isEnabled = enabled
    }
    @objc private func selectedEmoji(_ sender: UIButton) {
        guard let emoji = sender.title(for: .normal) else { return }
        onEmoji?(emoji)
    }
}
