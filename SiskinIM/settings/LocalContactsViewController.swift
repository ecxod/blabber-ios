import UIKit
import Contacts
import ContactsUI
import Martin
import Combine

/// The system picker grants only the selected snapshot; no address-book permission.
final class LocalContactsViewController: UITableViewController, CNContactPickerDelegate {
    private struct Entry {
        let account: BareJID;
        let jid: BareJID;
        let name: String;
    }
    private var entries: [Entry] = [];
    private var selectedEntry: Entry?;
    private var changes: AnyCancellable?;

    override func viewDidLoad() {
        super.viewDidLoad();
        title = NSLocalizedString("Link contacts", comment: "local address book links");
        tableView.rowHeight = UITableView.automaticDimension;
        tableView.estimatedRowHeight = 76;
        changes = LocalContactOverrides.shared.changes.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadEntries() };
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
        reloadEntries();
    }
    private func reloadEntries() {
        let accounts = Set(AccountManager.getAccounts().map { $0.stringValue });
        var result = DBRosterStore.instance.items.compactMap { item -> Entry? in
            guard let account = item.context?.userBareJid, accounts.contains(account.stringValue),
                  !item.annotations.contains(where: { $0.type == "mix" }) else { return nil };
            return Entry(account: account, jid: item.jid.bareJid, name: item.name ?? item.jid.bareJid.stringValue);
        };
        // Keep links visible/removable after a contact disappears from the roster.
        for link in LocalContactOverrides.shared.links where accounts.contains(link.account) {
            if !result.contains(where: { $0.account.stringValue == link.account && $0.jid.stringValue == link.jid }) {
                result.append(Entry(account: BareJID(link.account), jid: BareJID(link.jid), name: link.jid));
            };
        };
        entries = result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending };
        tableView.reloadData();
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return NSLocalizedString("Choose an XMPP contact, then a contact from your iPhone. The selected name, photo, email addresses and XMPP addresses are copied only to this iPhone. To update them, link the contact again. Swipe to remove a link. CardDAV contacts configured in iOS are available here too.", comment: "local linking explanation");
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil);
        let entry = entries[indexPath.row];
        let link = LocalContactOverrides.shared.link(account: entry.account.stringValue, jid: entry.jid.stringValue, includingDisabled: true);
        cell.textLabel?.text = link?.name ?? entry.name;
        cell.detailTextLabel?.text = entry.jid.stringValue + (link?.emails?.isEmpty == false ? "\n" + link!.emails!.joined(separator: ", ") : "") + "\n" + String.localizedStringWithFormat(NSLocalizedString("using %@", comment: "account label"), entry.account.stringValue);
        cell.detailTextLabel?.numberOfLines = 0;
        cell.textLabel?.adjustsFontForContentSizeCategory = true;
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true;
        cell.accessoryType = link == nil ? .disclosureIndicator : .checkmark;
        cell.accessibilityIdentifier = "localContactLinkRow";
        return cell;
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        selectedEntry = entries[indexPath.row];
        let picker = CNContactPickerViewController();
        picker.delegate = self;
        present(picker, animated: true);
    }
    func contactPickerDidCancel(_ picker: CNContactPickerViewController) { selectedEntry = nil }
    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        guard let entry = selectedEntry else { return };
        selectedEntry = nil;
        let formatted = CNContactFormatter.string(from: contact, style: .fullName)?.trimmingCharacters(in: .whitespacesAndNewlines);
        let name = (formatted?.isEmpty == false ? formatted : nil) ?? entry.name;
        var photo: Data?;
        if contact.isKeyAvailable(CNContactThumbnailImageDataKey), let data = contact.thumbnailImageData,
           let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 {
            let scale = min(1, 256 / max(image.size.width, image.size.height));
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale);
            let format = UIGraphicsImageRendererFormat(); format.scale = 1;
            photo = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.85);
        };
        let emails = contact.isKeyAvailable(CNContactEmailAddressesKey) ? Array(Set(contact.emailAddresses.map { String($0.value).trimmingCharacters(in: .whitespacesAndNewlines) }.filter(LocalContactOverrides.validAddress))).sorted() : []
        let xmpp = contact.isKeyAvailable(CNContactInstantMessageAddressesKey) ? Array(Set(contact.instantMessageAddresses.compactMap { item -> String? in
            let service = item.value.service.lowercased()
            guard service == "xmpp" || service == "jabber" else { return nil }
            let value = item.value.username.trimmingCharacters(in: .whitespacesAndNewlines)
            return LocalContactOverrides.validAddress(value) ? value : nil
        })).sorted() : []
        do {
            try LocalContactOverrides.shared.setLink(.init(account: entry.account.stringValue, jid: entry.jid.stringValue, name: name, photo: photo, emails: Array(emails.prefix(32)), xmppAddresses: Array(xmpp.prefix(32))));
        } catch { showError() };
    }
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        let entry = entries[indexPath.row];
        return LocalContactOverrides.shared.link(account: entry.account.stringValue, jid: entry.jid.stringValue, includingDisabled: true) != nil;
    }
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return };
        let entry = entries[indexPath.row];
        do { try LocalContactOverrides.shared.remove(account: entry.account.stringValue, jid: entry.jid.stringValue) }
        catch { showError() };
    }
    private func showError() {
        let alert = UIAlertController(title: NSLocalizedString("Address book", comment: "local contacts"), message: NSLocalizedString("The contact link could not be saved. Please try again.", comment: "local link save error"), preferredStyle: .alert);
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button"), style: .default));
        present(alert, animated: true);
    }
}
