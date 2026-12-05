import UIKit
import Martin

final class PublicRoomSearchController: UITableViewController, UISearchResultsUpdating {
    private var directory: PublicRoomDirectory?
    private var results: [PublicRoomDirectory.Room] = []
    private var query = ""
    private var status = ""
    private var lastRefresh = Date.distantPast
    var onSelect: ((PublicRoomDirectory.Room) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 90
        status = NSLocalizedString("Loading our group directory…", comment: "group search status")
        reloadDirectory()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if Date().timeIntervalSince(lastRefresh) >= 86400 { reloadDirectory() }
    }
    private func reloadDirectory() {
        lastRefresh = Date()
        PublicRoomDirectory.load { [weak self] result, cached in
            guard let self = self else { return }
            switch result {
            case .success(let directory):
                self.directory = directory
                self.status = String.localizedStringWithFormat(NSLocalizedString("%d public groups · Snapshot: %@", comment: "group directory status"), directory.rooms.count, String(directory.updatedAt.prefix(10)))
                if cached { self.status += " · " + NSLocalizedString("Cached", comment: "directory cache status") }
            case .failure:
                self.status = NSLocalizedString("Our group directory is temporarily unavailable.", comment: "directory error")
                self.lastRefresh = Date().addingTimeInterval(-86400 + 60)
            }
            self.filter()
        }
    }
    func updateSearchResults(for searchController: UISearchController) {
        query = searchController.searchBar.text ?? ""
        filter()
    }
    private func filter() {
        results = directory?.search(query) ?? []
        tableView.reloadData()
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { results.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        status + "\n" + NSLocalizedString("Public groups indexed by search.jabber.network, mirrored by xmpp.de approximately weekly. Searching happens on your iPhone; no search terms are sent. Up to 200 matches are shown.", comment: "private directory explanation")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let room = results[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = room.name.isEmpty ? room.address : room.name
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.text = room.address + "\n" + room.description
        cell.detailTextLabel?.numberOfLines = 3
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelect?(results[indexPath.row])
    }
}
