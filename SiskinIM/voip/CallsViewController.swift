import UIKit
import Martin
import Combine

final class CallsViewController: UITableViewController {
    private let scope = UISegmentedControl(items: [NSLocalizedString("All", comment: "calls filter"), NSLocalizedString("Missed", comment: "calls filter")])
    private var rows: [CallHistoryStore.Entry] = []
    private var subscriptions = Set<AnyCancellable>()
    private var accounts: Set<String> { Set(AccountManager.getAccounts().map { $0.stringValue }) }
    private let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Calls", comment: "calls tab")
        tableView.accessibilityIdentifier = "call-history-list"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 68
        let contactPress = UILongPressGestureRecognizer(target: self, action: #selector(contactPressed(_:)))
        contactPress.cancelsTouchesInView = true
        tableView.addGestureRecognizer(contactPress)
        scope.selectedSegmentIndex = 0
        scope.accessibilityIdentifier = "call-history-filter"
        scope.addTarget(self, action: #selector(reloadHistory), for: .valueChanged)
        navigationItem.titleView = scope
        let clear = UIBarButtonItem(image: BlabberIconStyle.image(systemName: "trash"), style: .plain, target: self, action: #selector(clearHistory))
        clear.accessibilityLabel = NSLocalizedString("Clear call history", comment: "call history action")
        clear.accessibilityIdentifier = "clear-call-history"
        navigationItem.rightBarButtonItem = clear
        NotificationCenter.default.publisher(for: CallHistoryStore.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadHistory() }.store(in: &subscriptions)
        AccountManager.accountEventsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadHistory() }.store(in: &subscriptions)
        DBRosterStore.instance.$items.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadHistory() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: CallHistorySync.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadHistory() }.store(in: &subscriptions)
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(refreshServerHistory), for: .valueChanged)
        reloadHistory()
    }
    @objc private func refreshServerHistory() {
        for account in AccountManager.getAccounts() {
            if let client = XmppService.instance.getClient(for: account) { CallHistorySync.shared.refresh(client: client) }
        }
        refreshControl?.endRefreshing()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        scope.selectedSegmentTintColor = BlabberHeaderStyle.selectedFieldBackground
        scope.setTitleTextAttributes([.foregroundColor: BlabberHeaderStyle.foreground], for: .normal)
        scope.setTitleTextAttributes([.foregroundColor: BlabberHeaderStyle.foreground], for: .selected)
        reloadHistory()
        refreshServerHistory()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        CallHistoryStore.shared.markRead(accounts: accounts)
    }
    @objc private func reloadHistory() {
        rows = CallHistoryStore.shared.snapshot(accounts: accounts).filter { scope.selectedSegmentIndex == 0 || $0.status == .missed }
        if viewIfLoaded?.window != nil && navigationController?.visibleViewController === self { CallHistoryStore.shared.markRead(accounts: accounts) }
        let empty = UILabel()
        empty.text = NSLocalizedString(scope.selectedSegmentIndex == 1 ? "No missed calls" : "No calls yet", comment: "empty call history")
        empty.textColor = .secondaryLabel; empty.textAlignment = .center; empty.numberOfLines = 0
        tableView.backgroundView = rows.isEmpty ? empty : nil
        navigationItem.rightBarButtonItem?.isEnabled = rows.contains { $0.status != .ongoing }
        tableView.reloadData()
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let entry = rows[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.accessibilityIdentifier = "call-history-" + entry.id.uuidString
        let storedName = DBRosterStore.instance.item(for: BareJID(entry.account), jid: JID(BareJID(entry.peer)))?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = storedName.flatMap { $0.isEmpty ? nil : $0 } ?? entry.peer
        let heading = NSMutableAttributedString(string: name, attributes: [
            .font: UIFont.preferredFont(forTextStyle: .headline),
            .foregroundColor: entry.status == .missed ? UIColor.systemRed : UIColor.label
        ])
        heading.append(NSAttributedString(string: " (" + entry.account + ")", attributes: [
            .font: UIFont.preferredFont(forTextStyle: .caption1),
            .foregroundColor: UIColor.secondaryLabel
        ]))
        cell.textLabel?.attributedText = heading
        cell.textLabel?.numberOfLines = 0
        let direction = NSLocalizedString(entry.direction == .incoming ? "Incoming" : "Outgoing", comment: "call direction")
        var summary = direction + " · " + timestampFormatter.string(from: entry.startedAt)
        if entry.status != .missed && entry.status != .completed { summary += " · " + label(for: entry.status) }
        if let duration = entry.duration {
            let seconds = Int(duration)
            summary += " · " + String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        cell.detailTextLabel?.text = summary
        cell.detailTextLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 0
        cell.imageView?.image = BlabberIconStyle.image(systemName: entry.video ? "video.fill" : "phone.fill")
        cell.imageView?.tintColor = entry.status == .missed ? .systemRed : view.tintColor
        cell.accessoryType = .disclosureIndicator
        // Keep the missed-call outcome available without relying on color for
        // VoiceOver, even though its redundant visible text has been removed.
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = [name, entry.account, summary, entry.status == .missed ? label(for: .missed) : nil].compactMap { $0 }.joined(separator: ", ")
        cell.accessibilityCustomActions = [UIAccessibilityCustomAction(name: contactActionTitle(for: entry)) { [weak self] _ in
            guard let self = self else { return false }
            self.openContact(for: entry)
            return true
        }]
        return cell
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        ([CallHistoryStore.shared.storageUnavailable ? NSLocalizedString("Call history could not be saved on this iPhone.", comment: "call storage failure") : nil] + AccountManager.getAccounts().sorted { $0.stringValue < $1.stringValue }.map { $0.stringValue + ": " + CallHistorySync.shared.status(account: $0) }).compactMap { $0 }.joined(separator: "\n")
    }
    private func label(for status: CallHistoryStore.Status) -> String {
        switch status {
        case .ongoing: return NSLocalizedString("In progress", comment: "call result")
        case .completed: return NSLocalizedString("Connected", comment: "call result")
        case .missed: return NSLocalizedString("Missed call", comment: "call result")
        case .declined: return NSLocalizedString("Declined", comment: "call result")
        case .cancelled: return NSLocalizedString("Cancelled", comment: "call result")
        case .failed: return NSLocalizedString("Not connected", comment: "call result")
        case .interrupted: return NSLocalizedString("Interrupted", comment: "call result")
        case .answeredElsewhere: return NSLocalizedString("Handled on another device", comment: "call result")
        }
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let entry = rows[indexPath.row]
        guard entry.status != .ongoing else { return }
        let picker = UIAlertController(title: entry.peer, message: entry.account, preferredStyle: .actionSheet)
        for (title, media) in [("Audio call", [Call.Media.audio]), ("Video call", [Call.Media.audio, .video])] {
            picker.addAction(UIAlertAction(title: NSLocalizedString(title, comment: "call history callback"), style: .default) { [weak self] _ in
                guard let self = self else { return }
                VideoCallController.call(jid: BareJID(entry.peer), from: BareJID(entry.account), media: media, sender: self)
            })
        }
        picker.addAction(UIAlertAction(title: contactActionTitle(for: entry), style: .default) { [weak self, weak picker] _ in
            picker?.dismiss(animated: true) { [weak self] in self?.openContact(for: entry) }
        })
        picker.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        picker.popoverPresentationController?.sourceView = (tableView.cellForRow(at: indexPath) as UIView?) ?? view
        picker.popoverPresentationController?.sourceRect = tableView.cellForRow(at: indexPath)?.bounds ?? view.bounds
        present(picker, animated: true)
    }
    private func contactActionTitle(for entry: CallHistoryStore.Entry) -> String {
        let exists = DBRosterStore.instance.item(for: BareJID(entry.account), jid: JID(BareJID(entry.peer))) != nil
        return NSLocalizedString(exists ? "Edit contact" : "Add contact", comment: "call history contact action")
    }
    @objc private func contactPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let index = tableView.indexPathForRow(at: gesture.location(in: tableView)),
              rows.indices.contains(index.row) else { return }
        openContact(for: rows[index.row])
    }
    private func openContact(for entry: CallHistoryStore.Entry) {
        guard presentedViewController == nil,
              AccountManager.getAccount(for: BareJID(entry.account)) != nil else { return }
        let navigation = UIStoryboard(name: "Main", bundle: nil).instantiateViewController(withIdentifier: "RosterItemEditNavigationController") as! UINavigationController
        let editor = navigation.visibleViewController as! RosterItemEditViewController
        editor.account = BareJID(entry.account)
        editor.jid = JID(BareJID(entry.peer))
        editor.title = contactActionTitle(for: entry)
        navigation.modalPresentationStyle = .formSheet
        present(navigation, animated: true)
    }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let entry = rows[indexPath.row]
        guard entry.status != .ongoing else { return nil }
        let delete = UIContextualAction(style: .destructive, title: NSLocalizedString("Delete", comment: "")) { _, _, done in
            CallHistoryStore.shared.remove(id: entry.id, account: entry.account); done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
    @objc private func clearHistory() {
        let alert = UIAlertController(title: NSLocalizedString("Clear call history", comment: ""), message: NSLocalizedString("Delete completed call entries on all devices for these accounts?", comment: "synchronized call history deletion"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Delete", comment: ""), style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            CallHistoryStore.shared.clear(accounts: self.accounts)
        })
        present(alert, animated: true)
    }
}
