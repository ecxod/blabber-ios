import UIKit
import Martin
import Combine

/// XMPP stores groups on roster items, so a group without contacts is a local draft.
private enum ContactGroups {
    static let draftKey = "blabber.contactGroupDrafts.v1"

    static func drafts(_ account: BareJID) -> [String] {
        (UserDefaults.standard.dictionary(forKey: draftKey)?[account.stringValue] as? [String]) ?? []
    }
    static func remember(_ name: String, account: BareJID, remove: Bool = false) {
        var all = UserDefaults.standard.dictionary(forKey: draftKey) ?? [:]
        var names = Set(drafts(account))
        if remove { names.remove(name) } else { names.insert(name) }
        all[account.stringValue] = names.sorted()
        UserDefaults.standard.set(all, forKey: draftKey)
    }
    static func names(_ account: BareJID) -> [String] {
        Set(drafts(account) + DBRosterStore.instance.items(for: account).flatMap { $0.groups }).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    /// Change only this group's membership. Preserve the latest name and other groups.
    /// Sequential requests stop on failure; acknowledged changes remain on the server.
    static func change(account: BareJID, group: String, changes: [(JID, Bool)], completion: @escaping (Error?) -> Void) {
        func next(_ index: Int) {
            guard index < changes.count else { completion(nil); return }
            guard let client = XmppService.instance.getClient(for: account), client.isConnected,
                  let item = DBRosterStore.instance.item(for: account, jid: changes[index].0) else {
                completion(GroupError.unavailable); return
            }
            let (jid, include) = changes[index]
            var groups = item.groups.filter { $0 != group }
            if include { groups.append(group) }
            guard Set(groups) != Set(item.groups) else { next(index + 1); return }
            client.module(.roster).updateItem(jid: jid, name: item.name, groups: groups) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success: next(index + 1)
                    case .failure(let error): completion(error)
                    }
                }
            }
        }
        next(0)
    }
    enum GroupError: LocalizedError {
        case unavailable
        var errorDescription: String? { NSLocalizedString("Connect the account before changing contact groups.", comment: "roster groups offline") }
    }
    static func showError(_ error: Error, on owner: UIViewController) {
        let text = NSLocalizedString("Some changes could not be saved. Changes already confirmed by the server are retained. Reopen the group to check its members.", comment: "partial roster update")
        let alert = UIAlertController(title: NSLocalizedString("Contact groups", comment: "roster groups"), message: text + "\n\n" + error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        owner.present(alert, animated: true)
    }
}

final class ContactGroupsViewController: UITableViewController {
    private var account: BareJID? = AccountManager.getAccounts().first
    private var groups: [String] = []
    private var subscription: AnyCancellable?
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Contact groups", comment: "roster groups")
        tableView.accessibilityIdentifier = "contactGroupsList"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(createGroup))
        subscription = DBRosterStore.instance.$items.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reload() }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        reload()
    }
    private func reload() {
        groups = account.map { ContactGroups.names($0) } ?? []
        tableView.reloadData()
        navigationItem.rightBarButtonItem?.isEnabled = !busy && account != nil
    }
    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : groups.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 1 ? NSLocalizedString("Contact groups", comment: "roster groups") : nil
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        return NSLocalizedString("Groups with contacts are saved on your XMPP server and synchronized with other clients. Empty groups are kept on this iPhone until a contact is added. Deleting a group keeps its contacts and their other groups.", comment: "roster group storage")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 {
            cell.textLabel?.text = NSLocalizedString("Account", comment: "")
            cell.detailTextLabel?.text = account?.stringValue ?? NSLocalizedString("No accounts", comment: "")
        } else {
            let name = groups[indexPath.row]
            cell.textLabel?.text = name
            let count = account.map { a in DBRosterStore.instance.items(for: a).filter { $0.groups.contains(name) }.count } ?? 0
            cell.detailTextLabel?.text = String.localizedStringWithFormat(NSLocalizedString("%d contacts", comment: "roster group count"), count)
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !busy else { return }
        if indexPath.section == 0 { chooseAccount(); return }
        guard let account = account else { return }
        navigationController?.pushViewController(ContactGroupMembersController(account: account, group: groups[indexPath.row]), animated: true)
    }
    private func chooseAccount() {
        let sheet = UIAlertController(title: NSLocalizedString("Account", comment: ""), message: nil, preferredStyle: .actionSheet)
        for value in AccountManager.getAccounts() {
            sheet.addAction(UIAlertAction(title: value.stringValue, style: .default) { [weak self] _ in self?.account = value; self?.reload() })
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.sourceView = tableView
        sheet.popoverPresentationController?.sourceRect = tableView.rectForRow(at: IndexPath(row: 0, section: 0))
        present(sheet, animated: true)
    }
    @objc private func createGroup() {
        guard let account = account, !busy else { return }
        let alert = UIAlertController(title: NSLocalizedString("Create contact group", comment: "roster group creation"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = NSLocalizedString("Group name", comment: "roster group name")
            field.accessibilityIdentifier = "contactGroupName"
        }
        let create = UIAlertAction(title: NSLocalizedString("Create", comment: ""), style: .default) { [weak self, weak alert] _ in
            guard let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            ContactGroups.remember(name, account: account)
            self?.reload()
            self?.navigationController?.pushViewController(ContactGroupMembersController(account: account, group: name), animated: true)
        }
        alert.addAction(create)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, !busy, let account = account else { return nil }
        let name = groups[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: NSLocalizedString("Delete", comment: "")) { [weak self] _, _, done in
            done(false)
            self?.confirmDelete(name, account: account)
        }
        let config = UISwipeActionsConfiguration(actions: [delete]); config.performsFirstActionWithFullSwipe = false
        return config
    }
    private func confirmDelete(_ group: String, account: BareJID) {
        let alert = UIAlertController(title: group, message: NSLocalizedString("Delete this group? Its contacts and their other groups will be kept.", comment: "delete roster group confirmation"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Delete", comment: ""), style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.busy = true; self.reload(); self.tableView.isUserInteractionEnabled = false
            self.navigationItem.hidesBackButton = true
            let changes = DBRosterStore.instance.items(for: account).filter { $0.groups.contains(group) }.map { ($0.jid, false) }
            ContactGroups.change(account: account, group: group, changes: changes) { [weak self] error in
                guard let self = self else { return }
                self.busy = false; self.tableView.isUserInteractionEnabled = true; self.navigationItem.hidesBackButton = false
                if error == nil { ContactGroups.remember(group, account: account, remove: true) }
                self.reload()
                if let error = error { ContactGroups.showError(error, on: self) }
            }
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
}

private final class ContactGroupMembersController: UITableViewController {
    private let account: BareJID
    private let group: String
    private var contacts: [RosterItem] = []
    private var initial: Set<JID> = []
    private var selected: Set<JID> = []
    private var busy = false

    init(account: BareJID, group: String) {
        self.account = account; self.group = group
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = group
        tableView.accessibilityIdentifier = "contactGroupMembers"
        contacts = DBRosterStore.instance.items(for: account).filter { !$0.annotations.contains { $0.type == "mix" } }.sorted {
            ($0.name ?? $0.jid.stringValue).localizedCaseInsensitiveCompare($1.name ?? $1.jid.stringValue) == .orderedAscending
        }
        initial = Set(contacts.filter { $0.groups.contains(group) }.map { $0.jid })
        selected = initial
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(save))
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { contacts.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Select the contacts belonging to this group, then Save. A contact can belong to several groups.", comment: "roster membership selection")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = contacts[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = item.name ?? item.jid.stringValue
        cell.detailTextLabel?.text = item.jid.stringValue
        cell.accessoryType = selected.contains(item.jid) ? .checkmark : .none
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !busy else { return }
        let jid = contacts[indexPath.row].jid
        if selected.contains(jid) { selected.remove(jid) } else { selected.insert(jid) }
        tableView.reloadRows(at: [indexPath], with: .none)
    }
    @objc private func save() {
        guard !busy else { return }
        let changes = initial.symmetricDifference(selected).map { ($0, selected.contains($0)) }
        busy = true
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.hidesBackButton = true
        tableView.isUserInteractionEnabled = false
        ContactGroups.change(account: account, group: group, changes: changes) { [weak self] error in
            guard let self = self else { return }
            self.busy = false; self.navigationItem.rightBarButtonItem?.isEnabled = true
            self.navigationItem.hidesBackButton = false; self.tableView.isUserInteractionEnabled = true
            if let error = error {
                // Reload acknowledged server state before offering a retry.
                self.initial = Set(DBRosterStore.instance.items(for: self.account).filter { $0.groups.contains(self.group) }.map { $0.jid })
                ContactGroups.showError(error, on: self)
            } else {
                ContactGroups.remember(self.group, account: self.account)
                self.navigationController?.popViewController(animated: true)
            }
        }
    }
}
