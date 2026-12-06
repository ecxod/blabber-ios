import UIKit

/// Native rows retain generous touch targets and work with VoiceOver and
/// Dynamic Type; the same controls apply to text, pictures, videos and audio.
final class MessageReactionsViewController: UITableViewController {
    private let item: ConversationEntry
    private var reactors: [MessageReactionStore.Reactor] = []
    private var sending = false
    private var own: [String] { reactors.first(where: { $0.mine })?.emojis ?? [] }
    private static let custom = "＋"

    init(item: ConversationEntry) {
        self.item = item
        super.init(style: .insetGrouped)
        title = NSLocalizedString("Reactions", comment: "message reactions title")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func show(item: ConversationEntry, from host: UIViewController) {
        let controller = MessageReactionsViewController(item: item)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .formSheet
        host.present(navigation, animated: true)
    }

    static func menu(item: ConversationEntry, host: UIViewController) -> UIAction? {
        guard MessageReactionStore.shared.target(for: item) != nil else { return nil }
        return UIAction(title: NSLocalizedString("React…", comment: "message context action"), image: BlabberIconStyle.image(systemName: "face.smiling")) { [weak host] _ in
            guard let host = host else { return }
            show(item: item, from: host)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 56
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        reload()
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: MessageReactionStore.changed, object: nil)
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func done() { dismiss(animated: true) }
    @objc private func changed(_ note: Notification) {
        guard note.userInfo?["account"] as? String == item.conversation.account.stringValue,
              note.userInfo?["jid"] as? String == item.conversation.jid.stringValue else { return }
        reload()
        if let message = note.userInfo?["error"] as? String { showError(message) }
    }
    private func reload() {
        reactors = MessageReactionStore.shared.reactors(for: item)
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? MessageReaction.suggestions.count + 2 : reactors.filter { !$0.emojis.isEmpty }.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? NSLocalizedString("Your reactions", comment: "reaction picker") : NSLocalizedString("Who reacted", comment: "reaction authors")
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? NSLocalizedString("Tap a selected emoji again to remove your reaction.", comment: "reaction help") : nil
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.numberOfLines = 0
        cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        if path.section == 0 {
            let count = MessageReaction.suggestions.count
            if path.row < count {
                let emoji = MessageReaction.suggestions[path.row]
                cell.textLabel?.text = emoji
                cell.textLabel?.font = .systemFont(ofSize: 28)
                cell.accessoryType = own.contains(emoji) ? .checkmark : .none
                cell.accessibilityLabel = emoji
                if own.contains(emoji) { cell.accessibilityTraits.insert(.selected) }
            } else {
                cell.textLabel?.text = path.row == count ? NSLocalizedString("Choose another emoji…", comment: "reaction custom picker") : NSLocalizedString("Remove my reactions", comment: "reaction removal")
                cell.textLabel?.textColor = path.row == count ? .label : .systemRed
            }
            cell.isUserInteractionEnabled = !sending
            cell.contentView.alpha = sending ? 0.5 : 1
        } else {
            let reactor = reactors.filter { !$0.emojis.isEmpty }[path.row]
            cell.textLabel?.text = reactor.name
            cell.detailTextLabel?.text = reactor.emojis.joined(separator: "  ")
            cell.selectionStyle = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard path.section == 0, !sending else { return }
        let count = MessageReaction.suggestions.count
        if path.row < count { toggle(MessageReaction.suggestions[path.row]) }
        else if path.row == count {
            let alert = UIAlertController(title: NSLocalizedString("Choose an emoji", comment: "reaction custom picker"), message: nil, preferredStyle: .alert)
            alert.addTextField { field in
                field.placeholder = "🙂"
                field.autocorrectionType = .no
                field.accessibilityLabel = NSLocalizedString("Emoji", comment: "reaction input")
            }
            alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
            alert.addAction(UIAlertAction(title: NSLocalizedString("Add", comment: ""), style: .default) { [weak self, weak alert] _ in
                let value = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard MessageReaction.emoji(value) else {
                    self?.showError(NSLocalizedString("Please enter a single emoji.", comment: "reaction invalid input")); return
                }
                self?.toggle(value)
            })
            present(alert, animated: true)
        } else { send([]) }
    }
    private func toggle(_ emoji: String) {
        var values = own
        if values.contains(emoji) { values.removeAll { $0 == emoji } }
        else { values.append(emoji) }
        send(values)
    }
    private func send(_ emojis: [String]) {
        sending = true
        tableView.reloadData()
        MessageReactionStore.shared.send(emojis: emojis, for: item) { [weak self] result in
            DispatchQueue.main.async {
                self?.sending = false
                self?.reload()
                if case .failure(let error) = result { self?.showError(error.localizedDescription) }
            }
        }
    }
    private func showError(_ message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: NSLocalizedString("Reaction could not be sent", comment: "reaction error title"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
