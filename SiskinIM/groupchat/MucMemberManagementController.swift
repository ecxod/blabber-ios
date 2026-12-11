import UIKit
import Martin

/// Persistent affiliations include offline members and banned users.
final class MucMemberManagementController: UITableViewController {
    private let room: Room
    private let affiliations: [MucAffiliation] = [.owner, .admin, .member, .outcast]
    private var entries: [MucAffiliation: [MucModule.RoomAffiliation]] = [:]
    private var failures: [MucAffiliation: String] = [:]
    private var request = UUID()
    init(room: Room) {
        self.room = room
        super.init(style: .insetGrouped)
        title = NSLocalizedString("Members and bans", comment: "MUC member management")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = "groupAffiliationList"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 60
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(reloadMembers))
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); request = UUID() }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reloadMembers() }
    @objc private func reloadMembers() {
        request = UUID()
        let token = request
        entries = [:]; failures = [:]; tableView.reloadData()
        guard room.state == .joined, room.context?.isConnected == true,
              [MucAffiliation.owner, .admin].contains(room.affiliation), let muc = room.context?.module(.muc) else {
            for affiliation in affiliations { failures[affiliation] = NSLocalizedString("Connect as a group owner or administrator to manage memberships.", comment: "MUC affiliation access") }
            tableView.reloadData(); return
        }
        for affiliation in affiliations {
            muc.getRoomAffiliations(from: room, with: affiliation) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self, self.request == token else { return }
                    switch result {
                    case .success(let values): self.entries[affiliation] = values.sorted { $0.jid.bareJid.stringValue < $1.jid.bareJid.stringValue }
                    case .failure(let error): self.failures[affiliation] = error.localizedDescription
                    }
                    self.tableView.reloadData()
                }
            }
        }
    }
    override func numberOfSections(in tableView: UITableView) -> Int { affiliations.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries[affiliations[section]]?.count ?? 0 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { MucManagementPolicy.affiliationTitle(affiliations[section].rawValue) }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let affiliation = affiliations[section]
        if let failure = failures[affiliation] { return failure }
        guard let values = entries[affiliation] else { return NSLocalizedString("Loading…", comment: "") }
        return values.isEmpty ? NSLocalizedString("No entries", comment: "empty MUC affiliation list") : nil
    }
    private func target(at path: IndexPath) -> MucMemberActions.Target? {
        guard affiliations.indices.contains(path.section), let values = entries[affiliations[path.section]], values.indices.contains(path.row) else { return nil }
        let entry = values[path.row]
        if affiliations[path.section] != .outcast,
           let occupant = room.occupants.first(where: { $0.jid?.bareJid == entry.jid.bareJid }) {
            return .init(occupant)
        }
        return .init(jid: entry.jid.bareJid, affiliation: affiliations[path.section].rawValue)
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        guard let target = target(at: path) else { return cell }
        cell.textLabel?.text = target.jid?.stringValue
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.text = MucManagementPolicy.affiliationTitle(target.affiliation)
        cell.accessibilityIdentifier = "groupMember-" + (target.jid?.stringValue ?? "")
        cell.accessoryType = MucMemberActions.policy(room: room, target: target).actions.isEmpty ? .none : .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard let target = target(at: path), room.state == .joined else { return }
        let actions = MucMemberActions.policy(room: room, target: target).actions
        guard !actions.isEmpty else { return }
        let alert = UIAlertController(title: target.name, message: MucManagementPolicy.affiliationTitle(target.affiliation), preferredStyle: .actionSheet)
        for action in actions {
            alert.addAction(UIAlertAction(title: action.title, style: action.destructive ? .destructive : .default) { [weak self] _ in
                guard let self = self else { return }
                MucMemberActions.confirm(action, room: self.room, target: target, host: self) { [weak self] in self?.reloadMembers() }
            })
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.popoverPresentationController?.sourceView = tableView
        alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: path)
        present(alert, animated: true)
    }
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt path: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let target = target(at: path) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self = self else { return nil }
            return UIMenu(title: target.name, children: MucMemberActions.menu(room: self.room, target: target, host: self) { [weak self] in self?.reloadMembers() })
        }
    }
}
