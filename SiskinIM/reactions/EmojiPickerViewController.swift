import UIKit
import CoreText

/// Offline Unicode picker. Use the system's emoji font, so older iOS releases
/// do not offer sequences they can only draw as missing boxes or separate glyphs.
final class EmojiPickerViewController: UICollectionViewController, UISearchResultsUpdating, UICollectionViewDelegateFlowLayout {
    private var groups: [EmojiCatalog.Group] = []
    private var visible: [EmojiCatalog.Group] = []
    private let selected: Set<String>
    private let onSelect: (String) -> Void
    private let search = UISearchController(searchResultsController: nil)

    init(selected: [String], onSelect: @escaping (String) -> Void) {
        self.selected = Set(selected)
        self.onSelect = onSelect
        let layout = UICollectionViewFlowLayout()
        layout.sectionHeadersPinToVisibleBounds = true
        layout.minimumInteritemSpacing = 4
        layout.minimumLineSpacing = 4
        layout.sectionInset = UIEdgeInsets(top: 4, left: 12, bottom: 20, right: 12)
        super.init(collectionViewLayout: layout)
        title = NSLocalizedString("Choose an emoji", comment: "reaction picker title")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func show(from host: UIViewController, selected: [String], onSelect: @escaping (String) -> Void) {
        let picker = EmojiPickerViewController(selected: selected, onSelect: onSelect)
        let navigation = UINavigationController(rootViewController: picker)
        navigation.modalPresentationStyle = host.traitCollection.userInterfaceIdiom == .pad ? .formSheet : .pageSheet
        if #available(iOS 15.0, *) {
            navigation.sheetPresentationController?.detents = [.medium(), .large()]
            navigation.sheetPresentationController?.prefersGrabberVisible = true
        }
        host.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "reactionEmojiPicker"
        collectionView.accessibilityIdentifier = "reactionEmojiGrid"
        collectionView.backgroundColor = .systemBackground
        collectionView.keyboardDismissMode = .onDrag
        collectionView.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        collectionView.register(CategoryHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "category")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = NSLocalizedString("Search emoji", comment: "emoji search")
        search.searchBar.searchTextField.accessibilityIdentifier = "reactionEmojiSearch"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        collectionView.backgroundView = spinner
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let groups = Self.supportedGroups
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.groups = groups
                self.updateSearchResults(for: self.search)
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged), name: UIContentSizeCategory.didChangeNotification, object: nil)
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func cancel() { dismiss(animated: true) }
    @objc private func textSizeChanged() { collectionView.reloadData(); collectionViewLayout.invalidateLayout() }
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.collectionViewLayout.invalidateLayout() })
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        visible = groups.compactMap { group in
            let entries = group.emojis.filter { $0.matches(query) }
            return entries.isEmpty ? nil : EmojiCatalog.Group(name: group.name, emojis: entries)
        }
        collectionView.reloadData()
        if visible.isEmpty {
            let label = UILabel()
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.text = NSLocalizedString(groups.isEmpty ? "Emoji list could not be loaded." : "No matching emoji", comment: "empty emoji picker")
            collectionView.backgroundView = label
        } else { collectionView.backgroundView = nil }
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }
    override func numberOfSections(in collectionView: UICollectionView) -> Int { visible.count }
    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { visible[section].emojis.count }
    override func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: path) as! EmojiCell
        let entry = visible[path.section].emojis[path.item]
        cell.configure(entry, selected: selected.contains(entry.emoji))
        return cell
    }
    override func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at path: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "category", for: path) as! CategoryHeader
        header.label.text = NSLocalizedString(visible[path.section].name, comment: "emoji category")
        return header
    }
    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        let emoji = visible[path.section].emojis[path.item].emoji
        search.searchBar.resignFirstResponder()
        // Finish dismissal before sending; errors can then be presented by the chat.
        dismiss(animated: true) { self.onSelect(emoji) }
    }
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        let minimum = max(56, EmojiCell.font.lineHeight + 12)
        let width = collectionView.bounds.width - collectionView.adjustedContentInset.left - collectionView.adjustedContentInset.right - 24
        let columns = max(1, floor((width + 4) / (minimum + 4)))
        return CGSize(width: floor((width - (columns - 1) * 4) / columns), height: minimum)
    }
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: max(44, UIFont.preferredFont(forTextStyle: .headline).lineHeight + 20))
    }

    static func canRender(_ emoji: String) -> Bool {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 32, nil)
        let text = NSAttributedString(string: emoji, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text as CFAttributedString)
        guard CTLineGetGlyphCount(line) == 1 else { return false }
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            guard CTRunGetGlyphCount(run) > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let runFont = attributes[kCTFontAttributeName] else { return false }
            let fontName = CTFontCopyPostScriptName(runFont as! CTFont) as String
            guard fontName.contains("AppleColorEmoji") else { return false }
            var glyph = CGGlyph()
            CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
            if glyph == 0 { return false }
        }
        return true
    }
    private static let supportedGroups: [EmojiCatalog.Group] = {
        (EmojiCatalog.shared?.groups ?? []).compactMap { group in
            let emojis = group.emojis.filter { canRender($0.emoji) }
            return emojis.isEmpty ? nil : EmojiCatalog.Group(name: group.name, emojis: emojis)
        }
    }()

    private final class EmojiCell: UICollectionViewCell {
        let label = UILabel()
        static var font: UIFont { UIFontMetrics(forTextStyle: .title1).scaledFont(for: .systemFont(ofSize: 34), maximumPointSize: 48) }
        override init(frame: CGRect) {
            super.init(frame: frame)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.textAlignment = .center
            contentView.addSubview(label)
            contentView.layer.cornerRadius = 12
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
            ])
            isAccessibilityElement = true
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        func configure(_ entry: EmojiCatalog.Entry, selected: Bool) {
            label.text = entry.emoji
            label.font = Self.font
            contentView.backgroundColor = selected ? .tertiarySystemFill : .clear
            contentView.layer.borderWidth = selected ? 2 : 0
            contentView.layer.borderColor = UIColor.systemGreen.resolvedColor(with: traitCollection).cgColor
            accessibilityLabel = entry.title() + " " + entry.emoji
            accessibilityIdentifier = "reactionEmoji-" + entry.emoji.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
            accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }
    private final class CategoryHeader: UICollectionReusableView {
        let label = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .systemBackground
            label.translatesAutoresizingMaskIntoConstraints = false
            label.font = .preferredFont(forTextStyle: .headline)
            label.adjustsFontForContentSizeCategory = true
            label.accessibilityTraits = .header
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
                label.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}
