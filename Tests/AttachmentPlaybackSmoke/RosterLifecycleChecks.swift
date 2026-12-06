import UIKit
import Combine

/// Synthetic accounts and no publishers/network. The driver inserts the actual
/// flat/grouped production providers here, changing only imports and visibility.
enum RosterLifecycleChecks {
    private static var retainedControllers: [UIViewController] = []
    struct BareJID: Hashable { let stringValue: String }
    struct JID { let bareJid: BareJID; var stringValue: String { bareJid.stringValue } }
    class Presence {}
    struct RosterItem { let jid: JID; let name: String?; let groups: [String] }
    enum RosterSortingOrder { case alphabetical, availability }
    protocol RosterProviderItem: AnyObject {
        var account: BareJID { get }
        var jid: BareJID { get }
        var presence: Presence? { get }
        var displayName: String { get }
    }
    protocol RosterProvider: AnyObject {
        func numberOfSections() -> Int
        func numberOfRows(in section: Int) -> Int
        func item(at indexPath: IndexPath) -> RosterProviderItem
        func sectionHeader(at: Int) -> String?
    }
    class LocalContactOverrides {
        struct Link { let name: String }
        static let shared = LocalContactOverrides()
        func link(account: String, jid: String) -> Link? { nil }
    }
    class RosterProviderAbstract<Item: RosterProviderItem> {
        weak var controller: AbstractRosterViewController?
        init(controller: AbstractRosterViewController) { self.controller = controller }
        func sort(items: [Item], order: RosterSortingOrder) -> [Item] { items }
        func newItem(rosterItem: RosterItem, account: BareJID, presence: Presence?) -> Item? { nil }
        func updateItems(items: [Item], order: RosterSortingOrder) {}
    }
    final class AbstractRosterViewController: UITableViewController {
        var roster: RosterProvider?
        override func numberOfSections(in tableView: UITableView) -> Int { roster?.numberOfSections() ?? 0 }
        override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { roster?.numberOfRows(in: section) ?? 0 }
        override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { UITableViewCell() }
    }

    // INSERT_PRODUCTION_ROSTER_PROVIDERS

    static func run() {
        precondition(!Thread.isMainThread)
        let account = BareJID(stringValue: "fixture@example.test")
        let peer = BareJID(stringValue: "peer@example.test")
        let (groupedController, grouped) = DispatchQueue.main.sync { () -> (AbstractRosterViewController, RosterProviderGrouped) in
            let controller = AbstractRosterViewController()
            let provider = RosterProviderGrouped(controller: controller)
            controller.roster = provider
            controller.loadViewIfNeeded()
            controller.tableView.reloadData()
            retainedControllers.append(controller)
            return (controller, provider)
        }
        let item = RosterProviderGroupedItem(account: account, jid: peer, presence: nil, displayName: "Fixture", groups: ["Friends"])
        grouped.updateItems(items: [item], order: .alphabetical)
        DispatchQueue.main.sync {
            SmokeApp.check(groupedController.tableView.numberOfSections == 1 && groupedController.tableView.numberOfRows(inSection: 0) == 1, "Active grouped roster must render its snapshot")
            // Same controller, but its data source has been cleared/replaced
            // during disappearance. The queued old provider is still retained.
            groupedController.roster = nil
            groupedController.tableView.reloadData()
        }
        grouped.updateItems(items: [], order: .alphabetical)
        DispatchQueue.main.sync {
            SmokeApp.check(grouped.numberOfSections() == 1 && groupedController.tableView.numberOfSections == 0, "Detached grouped provider must not mutate the hidden table")
            groupedController.roster = RosterProviderGrouped(controller: groupedController)
            groupedController.tableView.reloadData()
        }
        grouped.updateItems(items: [], order: .alphabetical)
        DispatchQueue.main.sync {
            SmokeApp.check(grouped.numberOfSections() == 1 && groupedController.tableView.numberOfSections == 0, "Replaced grouped provider must not delete sections from its successor")
        }

        let (flatController, flat) = DispatchQueue.main.sync { () -> (AbstractRosterViewController, RosterProviderFlat) in
            let controller = AbstractRosterViewController()
            let provider = RosterProviderFlat(controller: controller)
            controller.roster = provider
            controller.loadViewIfNeeded()
            controller.tableView.reloadData()
            retainedControllers.append(controller)
            return (controller, provider)
        }
        flat.updateItems(items: [RosterProviderFlatItem(account: account, jid: peer, presence: nil, displayName: "Fixture")], order: .alphabetical)
        DispatchQueue.main.sync {
            SmokeApp.check(flatController.tableView.numberOfRows(inSection: 0) == 1, "Active flat roster must render its snapshot")
            flatController.roster = RosterProviderFlat(controller: flatController)
            flatController.tableView.reloadData()
        }
        flat.updateItems(items: [], order: .alphabetical)
        DispatchQueue.main.sync {
            SmokeApp.check(flat.numberOfRows(in: 0) == 1 && flatController.tableView.numberOfRows(inSection: 0) == 0, "Replaced flat provider must not delete rows from its successor")
        }
        print("Native roster lifecycle PASS: active snapshots, detached grouped sections and replaced grouped/flat providers")
    }
}
