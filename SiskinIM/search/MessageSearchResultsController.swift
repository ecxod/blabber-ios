import UIKit
import Martin

final class MessageSearchResultsController: UITableViewController, UISearchResultsUpdating {
    var account: BareJID?
    var jid: BareJID?
    var onSelect: ((ConversationEntry) -> Void)?
    private var results: [ConversationEntry] = []
    private var pending: DispatchWorkItem?
    private var token = UUID()
    private var activeQuery = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 88
    }

    func updateSearchResults(for searchController: UISearchController) {
        pending?.cancel()
        let query = searchController.searchBar.text ?? ""
        activeQuery = query
        let request = UUID(); token = request
        guard MessageSearchQuery.expression(query) != nil else {
            results = []; showStatus(NSLocalizedString("Search locally stored messages", comment: "message search")); return
        }
        let account = self.account, jid = self.jid
        let work = DispatchWorkItem { [weak self] in
            DBChatHistoryStore.instance.searchHistory(for: account, with: jid.map { JID($0) }, search: query) { result in
                DispatchQueue.main.async {
                    guard let self = self, self.token == request else { return }
                    switch result {
                    case .success(let entries):
                        self.results = entries
                        self.showStatus(entries.isEmpty ? NSLocalizedString("No matching messages", comment: "message search") : nil)
                    case .failure:
                        self.results = []
                        self.showStatus(NSLocalizedString("Message search is currently unavailable.", comment: "message search error"))
                    }
                }
            }
        }
        pending = work
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func showStatus(_ text: String?) {
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.text = text
        tableView.backgroundView = text == nil ? nil : label
        tableView.reloadData()
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { results.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Search stays on this iPhone. The newest 200 matches are shown. Tap a result to jump to the message.", comment: "local search explanation")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let entry = results[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.numberOfLines = 3
        let conversation = DBChatStore.instance.conversation(for: entry.conversation.account, with: entry.conversation.jid)
        cell.textLabel?.text = [conversation?.displayName ?? entry.conversation.jid.stringValue, entry.sender.nickname].compactMap { $0 }.joined(separator: " · ")
        let date = DateFormatter.localizedString(from: entry.timestamp, dateStyle: .short, timeStyle: .short)
        if case .message(let body, _) = entry.payload {
            let firstWord = activeQuery.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map(String.init)
            var excerpt = String(body.prefix(300))
            if let word = firstWord, let match = body.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                let before = min(60, body.distance(from: body.startIndex, to: match.lowerBound))
                let start = body.index(match.lowerBound, offsetBy: -before)
                excerpt = (start == body.startIndex ? "" : "…") + String(body[start...].prefix(300))
            }
            cell.detailTextLabel?.text = date + " · " + entry.conversation.account.stringValue + "\n" + excerpt
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelect?(results[indexPath.row])
    }

    static func install(on owner: UIViewController, account: BareJID? = nil, jid: BareJID? = nil, onSelect: @escaping (ConversationEntry) -> Void) {
        let results = MessageSearchResultsController()
        results.account = account; results.jid = jid; results.onSelect = onSelect
        let search = UISearchController(searchResultsController: results)
        search.searchResultsUpdater = results
        search.searchBar.placeholder = NSLocalizedString("Search messages", comment: "search placeholder")
        search.searchBar.searchTextField.backgroundColor = .secondarySystemBackground
        search.searchBar.searchTextField.textColor = .label
        owner.navigationItem.searchController = search
        owner.navigationItem.hidesSearchBarWhenScrolling = false
        owner.definesPresentationContext = true
    }

    static func finishSelection(on owner: UIViewController, action: @escaping () -> Void) {
        if let search = owner.navigationItem.searchController, search.isActive {
            search.dismiss(animated: true, completion: action)
        } else { action() }
    }
}
