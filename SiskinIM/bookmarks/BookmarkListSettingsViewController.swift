import UIKit

enum BookmarkListPreferences {
    static var autojoinOnly: Bool { UserDefaults.standard.bool(forKey: "bookmarkList.autojoinOnly") }
    static var sortByAccount: Bool { UserDefaults.standard.bool(forKey: "bookmarkList.sortByAccount") }
    static var showJID: Bool { UserDefaults.standard.object(forKey: "bookmarkList.showJID") as? Bool ?? true }
}

final class BookmarkListSettingsViewController: UITableViewController {
    private let keys = ["bookmarkList.sortByAccount", "bookmarkList.autojoinOnly", "bookmarkList.showJID"];
    override func viewDidLoad() {
        super.viewDidLoad();
        title = NSLocalizedString("Bookmark settings", comment: "bookmark list preferences");
        tableView.rowHeight = UITableView.automaticDimension;
        tableView.estimatedRowHeight = 56;
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { keys.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return NSLocalizedString("These options change only this list on this iPhone. Autojoin and removal remain available for each room in its context menu. Bookmarks are synchronized by your XMPP server.", comment: "bookmark list behavior");
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let labels = [NSLocalizedString("Sort by account", comment: "bookmark ordering"),
                      NSLocalizedString("Only autojoined rooms", comment: "bookmark list filter"),
                      NSLocalizedString("Show room JID", comment: "bookmark address visibility")];
        let values = [BookmarkListPreferences.sortByAccount, BookmarkListPreferences.autojoinOnly, BookmarkListPreferences.showJID];
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
        cell.textLabel?.text = labels[indexPath.row];
        cell.textLabel?.numberOfLines = 0;
        cell.textLabel?.adjustsFontForContentSizeCategory = true;
        cell.selectionStyle = .none;
        let toggle = UISwitch();
        toggle.tag = indexPath.row;
        toggle.isOn = values[indexPath.row];
        toggle.accessibilityIdentifier = keys[indexPath.row];
        toggle.addTarget(self, action: #selector(changed(_:)), for: .valueChanged);
        cell.accessoryView = toggle;
        return cell;
    }
    @objc private func changed(_ toggle: UISwitch) {
        UserDefaults.standard.set(toggle.isOn, forKey: keys[toggle.tag]);
    }
}
