import UIKit

/// Public UIKit controls place quick reactions above an upright bubble snapshot
/// and the existing message actions below it, including on an inverted chat table.
@available(iOS 14.0, *)
class MessageReactionContextController: UIViewController {
    let strip: MessageReactionStrip
    var messageActions: UIMenu?
    private let snapshot: UIView
    private let sourceRect: CGRect
    private let preview = UIView()
    private let actions = UIStackView()
    private let actionScroll = UIScrollView()

    init(emojis: [String], sourceRect: CGRect, snapshot: UIView) {
        strip = MessageReactionStrip(emojis: emojis, compact: true)
        self.sourceRect = sourceRect
        self.snapshot = snapshot
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "messageReactionContext"
        view.accessibilityViewIsModal = true
        let backdrop = UIButton(type: .custom)
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.30)
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.frame = view.bounds
        backdrop.accessibilityLabel = NSLocalizedString("Close menu", comment: "message menu dismiss")
        backdrop.addTarget(self, action: #selector(close), for: .touchUpInside)
        view.addSubview(backdrop)
        strip.backgroundColor = .secondarySystemGroupedBackground
        strip.layer.cornerRadius = 24
        strip.accessibilityIdentifier = "messageQuickReactions"
        view.addSubview(strip)
        preview.accessibilityIdentifier = "messageBubblePreview"
        preview.clipsToBounds = true
        preview.layer.cornerRadius = 14
        preview.accessibilityElementsHidden = true
        snapshot.isUserInteractionEnabled = false
        preview.addSubview(snapshot)
        view.addSubview(preview)
        actionScroll.backgroundColor = .secondarySystemGroupedBackground
        actionScroll.layer.cornerRadius = 14
        actionScroll.clipsToBounds = true
        actionScroll.accessibilityIdentifier = "messageActionsBelowBubble"
        actions.axis = .vertical
        actionScroll.addSubview(actions)
        view.addSubview(actionScroll)
        append(messageActions?.children ?? [])
    }
    private func append(_ elements: [UIMenuElement]) {
        for element in elements {
            let attributes: UIMenuElement.Attributes = (element as? UIAction)?.attributes
                ?? ((element as? UIMenu)?.options.contains(.destructive) == true ? [.destructive] : [])
            if attributes.contains(.hidden) { continue }
            if let menu = element as? UIMenu, menu.options.contains(.displayInline) { append(menu.children); continue }
            let button = UIButton(type: .system)
            button.contentHorizontalAlignment = .left
            button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
            button.titleLabel?.font = .preferredFont(forTextStyle: .body)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.titleLabel?.numberOfLines = 0
            button.setTitle(element.title, for: .normal)
            button.setImage(element.image, for: .normal)
            button.titleEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: -8)
            button.tintColor = attributes.contains(.destructive) ? .systemRed : .label
            button.setTitleColor(button.tintColor, for: .normal)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            button.accessibilityIdentifier = "messageAction-\(actions.arrangedSubviews.count)"
            if let action = element as? UIAction {
                button.addAction(action, for: .touchUpInside)
                button.isEnabled = !action.attributes.contains(.disabled)
            } else if let menu = element as? UIMenu {
                // Keep the existing confirmation/report submenus and handlers.
                button.menu = menu
                button.showsMenuAsPrimaryAction = true
            }
            actions.addArrangedSubview(button)
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        let availableWidth = max(1, safe.width - 12)
        let availableHeight = max(1, safe.height - 16)
        let source = view.convert(sourceRect, from: nil)
        let stripWidth = min(390, availableWidth)
        let stripHeight = max(56, UIFont.preferredFont(forTextStyle: .title2).lineHeight + 24)
        let menuWidth = min(300, availableWidth)
        let menuIdeal = actions.systemLayoutSizeFitting(CGSize(width: menuWidth, height: UIView.layoutFittingCompressedSize.height), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let previewHeight = min(source.height, max(44, availableHeight * 0.38))
        let menuHeight = min(menuIdeal, max(48, availableHeight - stripHeight - previewHeight - 16))
        let totalHeight = stripHeight + previewHeight + menuHeight + 16
        let top = max(safe.minY + 8, min(source.minY - stripHeight - 8, safe.maxY - totalHeight - 8))
        func x(_ width: CGFloat) -> CGFloat { max(safe.minX + 6, min(source.midX - width / 2, safe.maxX - width - 6)) }
        strip.frame = CGRect(x: x(stripWidth), y: top, width: stripWidth, height: stripHeight)
        let previewWidth = min(source.width, availableWidth)
        preview.frame = CGRect(x: x(previewWidth), y: strip.frame.maxY + 8, width: previewWidth, height: previewHeight)
        snapshot.frame = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        actionScroll.frame = CGRect(x: x(menuWidth), y: preview.frame.maxY + 8, width: menuWidth, height: menuHeight)
        actions.frame = CGRect(x: 0, y: 0, width: menuWidth, height: menuIdeal)
        actionScroll.contentSize = actions.bounds.size
    }
    @objc private func close() { dismiss(animated: true) }
    override func accessibilityPerformEscape() -> Bool { close(); return true }
}
