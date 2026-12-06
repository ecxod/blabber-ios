import UIKit
import Martin

/// Files/Keychain key management stays in the app. It does not depend on an
/// external key server or on another installed application.
final class OpenPGPKeysViewController: UITableViewController, UIDocumentPickerDelegate {
    var screenTitle: String?
    private var account: BareJID? {
        didSet { if account != oldValue { importedBundleRows.removeAll() } }
    }
    private let contact: BareJID?;
    private var keys: [OpenPGPKeyStore.PublicKey] = [];
    private var busy = false;
    private enum ImportKind { case privateKey, publicKey(BareJID), backup, publicBundle }
    private var bundleKeys: [OpenPGPCrypto.TransferKey] = []
    private var importedBundleRows = Set<Int>()
    private var importing: ImportKind = .privateKey;
    private enum Action: String {
        case generate = "Generate OpenPGP key", importPrivate = "Import private key", importPublic = "Import public key"
        case importCollection = "Import public key collection", exportCollection = "Export public key collection"
        case exportPrivate = "Export active private key", backup = "Back up all private keys", restore = "Restore key backup"
        case publish = "Publish public keys", useDefault = "Use OpenPGP as default", licenses = "Open source licenses", fetch = "Fetch public keys"
    }
    private var actions: [Action] { own ? [.generate, .importPrivate, .importPublic, .importCollection, .exportCollection, .fetch, .exportPrivate, .backup, .restore, .publish, .useDefault, .licenses] : [.fetch, .importPublic, .licenses] }
    private var exportedFile: URL?;
    private var observer: NSObjectProtocol?;
    private let store = OpenPGPKeyStore.shared;
    private var beginPublicImport: Bool;
    private let onPublicImport: (() -> Void)?;
    private var incomingKey: Data?;
    private let suggestedKeyOwner: BareJID?;
    private var own: Bool { contact == nil || contact == account }

    init(account: BareJID? = nil, contact: BareJID? = nil, beginPublicImport: Bool = false, onPublicImport: (() -> Void)? = nil, incomingKey: Data? = nil, suggestedKeyOwner: BareJID? = nil) {
        self.account = account; self.contact = contact;
        self.beginPublicImport = beginPublicImport; self.onPublicImport = onPublicImport;
        self.incomingKey = incomingKey; self.suggestedKeyOwner = suggestedKeyOwner;
        super.init(style: .grouped);
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:contact:)") }
    deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }
    override func viewDidLoad() {
        super.viewDidLoad();
        title = screenTitle ?? "OpenPGP (OX)";
        tableView.rowHeight = UITableView.automaticDimension;
        tableView.estimatedRowHeight = 88;
        observer = NotificationCenter.default.addObserver(forName: OpenPGPKeyStore.changed, object: nil, queue: .main) { [weak self] _ in self?.reload() };
        if account == nil { account = AccountManager.getAccounts().first };
        reload();
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated);
        if let data = incomingKey { incomingKey = nil; openKeyCollection(data); return };
        if beginPublicImport { beginPublicImport = false; publicKeyOwner() };
    }
    static func presentChatImport(data: Data, account: BareJID, suggestedOwner: BareJID?, on owner: UIViewController) {
        guard !data.isEmpty, data.count <= OpenPGPChatKey.maxBytes else { return }
        let controller = OpenPGPKeysViewController(account: account, incomingKey: data, suggestedKeyOwner: suggestedOwner)
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: controller, action: #selector(closeChatImport))
        let navigation = UINavigationController(rootViewController: controller)
        navigation.isModalInPresentation = true
        owner.present(navigation, animated: true)
    }
    static func chatPresenter() -> UIViewController? {
        var owner = (UIApplication.shared.delegate as? AppDelegate)?.window?.rootViewController
        while let presented = owner?.presentedViewController { owner = presented }
        return owner
    }
    static func presentChatImport(file: URL, account: BareJID, suggestedOwner: BareJID?, on owner: UIViewController) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try OpenPGPChatKey.read(file: file) }
            DispatchQueue.main.async {
                guard owner.viewIfLoaded?.window != nil, owner.presentedViewController == nil else { return }
                switch result {
                case .success(let data): presentChatImport(data: data, account: account, suggestedOwner: suggestedOwner, on: owner)
                case .failure:
                    let alert = UIAlertController(title: "OpenPGP (OX)", message: NSLocalizedString("The key file could not be read or exceeds 16 MB.", comment: "key attachment read failure"), preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); owner.present(alert, animated: true)
                }
            }
        }
    }
    @objc private func closeChatImport() { if !busy { dismiss(animated: true) } }

    private func openKeyCollection(_ data: Data, publicOnly: Bool = false) {
        busy = true; reload()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try OpenPGPCrypto.execute(.init(operation: "readKeyBundle", key: data))
                guard let entries = result.transferKeys, !entries.isEmpty else { throw OpenPGPCrypto.Failure("File contains no OpenPGP keys") }
                guard !publicOnly || !entries.contains(where: { $0.isPrivate }) else { throw OpenPGPCrypto.Failure("This file contains a private key. Use Import private key for your own key.") }
                DispatchQueue.main.async {
                    self.busy = false
                    if entries.count == 1 && !publicOnly {
                        self.reload(); self.chooseReceivedKeyRole(entries[0].data)
                    } else {
                        self.bundleKeys = entries; self.importedBundleRows.removeAll(); self.reload()
                        self.tableView.scrollToRow(at: IndexPath(row: 0, section: 3), at: .top, animated: true)
                    }
                }
            } catch { DispatchQueue.main.async { self.busy = false; self.reload(); self.show(error) } }
        }
    }

    private func chooseReceivedKeyRole(_ data: Data) {
        busy = true; reload()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let info = try OpenPGPCrypto.execute(.init(operation: "keyInfo", key: data))
                guard let fingerprint = info.fingerprint, let isPrivate = info.isPrivate else { throw OpenPGPCrypto.Failure("Invalid public key") }
                DispatchQueue.main.async {
                    self.busy = false; self.reload()
                    let kind = NSLocalizedString(isPrivate ? "Private key" : "Public key only", comment: "")
                    let message = kind + "\n\n" + fingerprint + "\n\n" + NSLocalizedString("Import as your own key or associate this public key with a contact? Private keys can only be imported as your own.", comment: "received key role")
                    let alert = UIAlertController(title: NSLocalizedString("Import OpenPGP key", comment: "chat key import"), message: message, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: NSLocalizedString("Own key", comment: "key import role"), style: .default) { _ in
                        self.chooseOwnKeyAccount(data: data, isPrivate: isPrivate, fingerprint: fingerprint)
                    })
                    let foreign = UIAlertAction(title: NSLocalizedString("Contact's key", comment: "key import role"), style: .default) { _ in self.chooseReceivedKeyOwner(data) }
                    foreign.isEnabled = !isPrivate
                    alert.addAction(foreign)
                    alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
                    self.present(alert, animated: true)
                }
            } catch { DispatchQueue.main.async { self.busy = false; self.reload(); self.show(error) } }
        }
    }
    private func chooseOwnKeyAccount(data: Data, isPrivate: Bool, fingerprint: String) {
        let accounts = AccountManager.getAccounts()
        guard !accounts.isEmpty else { return }
        let proceed: (BareJID) -> Void = { account in
            self.account = account; self.reload()
            if !isPrivate { self.previewPublicKey(data: data, account: account, jid: account); return }
            let context = account.stringValue + "\n\n" + fingerprint + "\n\n" + NSLocalizedString("Import this as your active private key? Existing private keys are retained for old messages.", comment: "received private key")
            self.password(confirm: false, context: context) { password in
                self.work {
                    let result = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: account.stringValue, key: data, password: password, addIdentity: true))
                    try self.store.addSecret(result, account: account.stringValue)
                    OpenPGPArchiveStore.shared.retry(account: account.stringValue)
                    return nil
                }
            }
        }
        if accounts.count == 1 { proceed(accounts[0]); return }
        let alert = UIAlertController(title: NSLocalizedString("Account", comment: ""), message: nil, preferredStyle: .alert)
        for account in accounts { alert.addAction(UIAlertAction(title: account.stringValue, style: .default) { _ in proceed(account) }) }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
    private func chooseReceivedKeyOwner(_ data: Data, onImported: (() -> Void)? = nil) {
        guard let account = account else { return }
        let picker = OpenPGPImportContactController(account: account, suggested: suggestedKeyOwner)
        let navigation = UINavigationController(rootViewController: picker)
        picker.onSelect = { [weak self, weak navigation] jid in
            navigation?.dismiss(animated: true) {
                self?.previewPublicKey(data: data, account: account, jid: jid, onImported: onImported)
            }
        }
        present(navigation, animated: true)
    }
    private func reload() {
        let versions = account.map { store.keys(account: $0.stringValue, jid: (contact ?? $0).stringValue) } ?? [];
        keys = Dictionary(grouping: versions, by: { $0.fingerprint }).values.compactMap { group in group.first(where: { $0.advertised }) ?? group.last }.sorted { $0.fingerprint < $1.fingerprint };
        tableView.reloadData();
    }
    override func numberOfSections(in tableView: UITableView) -> Int { bundleKeys.isEmpty ? 3 : 4 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section { case 0: return 1; case 1: return keys.count; case 3: return bundleKeys.count; default: return actions.count }
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 3 { return NSLocalizedString("Public keys in file", comment: "public collection preview") };
        return [NSLocalizedString("Account", comment: ""), NSLocalizedString("OpenPGP fingerprints", comment: ""), NSLocalizedString("Key management", comment: "")][section];
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 3 { return NSLocalizedString("Select a public key and assign it to a contact. No key is imported or published until you confirm its assignment.", comment: "public collection preview") };
        if section == 1 { return NSLocalizedString("Blabber automatically retrieves and accepts public keys published through XMPP. Comparing fingerprints is optional; a personal confirmation is shown separately. Old private keys are retained for old messages.", comment: "") };
        if section == 2 && own { return NSLocalizedString("Keep your key backup and its password safely. Neither the server nor Blabber can recover lost private keys. Message history must also remain available locally or in the server archive.", comment: "") };
        return nil;
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil);
        cell.textLabel?.numberOfLines = 0;
        cell.detailTextLabel?.numberOfLines = 0;
        if indexPath.section == 0 {
            cell.textLabel?.text = account?.stringValue ?? NSLocalizedString("No account", comment: "");
            cell.detailTextLabel?.text = contact?.stringValue;
            cell.accessoryType = contact == nil ? .disclosureIndicator : .none;
        } else if indexPath.section == 1 {
            let key = keys[indexPath.row];
            cell.textLabel?.text = stride(from: 0, to: key.fingerprint.count, by: 4).map { offset -> String in
                let start = key.fingerprint.index(key.fingerprint.startIndex, offsetBy: offset);
                return String(key.fingerprint[start..<key.fingerprint.index(start, offsetBy: min(4, key.fingerprint.count - offset))]);
            }.joined(separator: " ");
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .regular);
            let active = own && key.fingerprint == store.active(account: key.account);
            let privateKey = own && store.fingerprints(account: key.account).contains(key.fingerprint);
            let kind = active ? "Active private key" : (privateKey ? "Private key on this iPhone" : "Public key only");
            cell.detailTextLabel?.text = [NSLocalizedString(kind, comment: ""),
                NSLocalizedString(key.isVerified ? "Verified" : (key.trusted ? "Accepted automatically" : "Not verified"), comment: ""),
                key.serverProposal == true ? NSLocalizedString("Found on a public keyserver · confirm assignment", comment: "key source") : (key.advertised ? nil : NSLocalizedString("Archive key", comment: "")),
                key.legacyOnly == true ? NSLocalizedString("Classic OpenPGP only", comment: "key format") : nil,
                store.explicitSelection(account: key.account, jid: key.jid, format: .ox).contains(key.fingerprint) ? NSLocalizedString("Selected for OX encryption", comment: "selected key") : nil,
                store.explicitSelection(account: key.account, jid: key.jid, format: .classic).contains(key.fingerprint) ? NSLocalizedString("Selected for classic PGP encryption", comment: "selected key") : nil,
                key.canEncrypt ? nil : NSLocalizedString("Cannot encrypt new messages", comment: "")].compactMap { $0 }.joined(separator: " · ");
            cell.accessoryType = key.isVerified ? .checkmark : .none;
        } else if indexPath.section == 3 {
            let key = bundleKeys[indexPath.row]
            cell.textLabel?.text = key.identities.isEmpty ? NSLocalizedString("Public key only", comment: "") : key.identities.joined(separator: "\n")
            cell.detailTextLabel?.text = key.fingerprint
            cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 15, weight: .regular)
            cell.accessoryType = importedBundleRows.contains(indexPath.row) ? .checkmark : .disclosureIndicator
            cell.accessibilityIdentifier = "public-key-collection-" + String(indexPath.row)
        } else {
            cell.textLabel?.text = NSLocalizedString(actions[indexPath.row].rawValue, comment: "");
            cell.accessoryType = .disclosureIndicator;
        };
        cell.isUserInteractionEnabled = !busy;
        return cell;
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        guard !busy, let account = account else { return };
        if indexPath.section == 0 && contact == nil {
            let picker = TablePickerViewController<BareJID>(style: .grouped, options: AccountManager.getAccounts(), value: account, labelFn: { $0.stringValue });
            picker.sink(receiveValue: { [weak self] value in self?.account = value; self?.reload() });
            navigationController?.pushViewController(picker, animated: true); return;
        };
        if indexPath.section == 1 { selectKey(keys[indexPath.row]); return };
        if indexPath.section == 3 {
            let row = indexPath.row
            chooseReceivedKeyOwner(bundleKeys[row].data, onImported: { [weak self] in self?.importedBundleRows.insert(row); self?.reload() })
            return
        };
        guard indexPath.section == 2 else { return };
        let action = actions[indexPath.row];
        switch action {
        case .licenses: licenses();
        case .fetch: fetch();
        case .importPublic: publicKeyOwner();
        case .generate:
            confirm(NSLocalizedString("Generate another key? Keep a backup of all existing keys to read old messages.", comment: "")) {
                self.work { try self.store.addSecret(OpenPGPCrypto.execute(.init(operation: "generate", account: account.stringValue)), account: account.stringValue); return nil };
            };
        case .importPrivate: pickFile(.privateKey);
        case .importCollection: pickFile(.publicBundle);
        case .exportCollection:
            work {
                let result = try OpenPGPCrypto.execute(.init(operation: "exportPublicBundle", publicKeys: self.store.trustedPublicKeys(account: account.stringValue)))
                guard let data = result.data else { throw OpenPGPCrypto.Failure("Could not export public keys") }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Blabber-public-" + UUID().uuidString + ".asc")
                try data.write(to: url, options: [.atomic, .completeFileProtection]); return url
            };
        case .exportPrivate, .backup:
            password(confirm: true) { password in
                self.work {
                    let result: OpenPGPCrypto.Response;
                    if action == .exportPrivate {
                        result = try OpenPGPCrypto.execute(.init(operation: "exportSecret", key: self.store.activeSecret(account: account.stringValue), password: password));
                    } else {
                        result = try OpenPGPCrypto.execute(.init(operation: "backup", account: account.stringValue, secretKeys: self.store.secrets(account: account.stringValue), publicKeys: self.store.trustedPublicKeys(account: account.stringValue), password: password));
                    };
                    guard let data = result.data else { throw OpenPGPCrypto.Failure("Empty key backup") };
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Blabber-" + UUID().uuidString + (action == .exportPrivate ? ".asc" : ".pgp"));
                    try data.write(to: url, options: [.atomic, .completeFileProtection]); return url;
                };
            };
        case .restore: pickFile(.backup);
        case .publish: publish();
        case .useDefault:
            guard store.active(account: account.stringValue) != nil else { show(OpenPGPCrypto.Failure("Create or import an OpenPGP key first.")); return };
            Settings.messageEncryption = .openpgp; reload();
        }
    }
    private func licenses() {
        let controller = UIViewController();
        controller.title = NSLocalizedString("Open source licenses", comment: "");
        let text = UITextView(); text.isEditable = false;
        text.font = UIFont.preferredFont(forTextStyle: .body);
        text.backgroundColor = .systemBackground;
        text.text = Bundle.main.url(forResource: "OpenPGP-Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) };
        controller.view = text;
        navigationController?.pushViewController(controller, animated: true);
    }
    private func selectKey(_ key: OpenPGPKeyStore.PublicKey) {
        let alert = UIAlertController(title: NSLocalizedString("OpenPGP fingerprint", comment: ""), message: key.jid + "\n\n" + key.fingerprint, preferredStyle: .alert);
        if key.serverProposal == true {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Use this key for this contact", comment: "confirm key binding"), style: .default) { _ in
                do { try self.store.acceptSuggestion(account: key.account, jid: key.jid, fingerprint: key.fingerprint); OpenPGPArchiveStore.shared.retry(account: key.account) }
                catch { self.show(error) }
            })
        }
        if !own && key.trusted && key.canEncrypt {
            let formats: [OpenPGPKeyStore.Format] = key.legacyOnly == true ? [.classic] : [.ox, .classic]
            for format in formats {
                let title = format == .ox ? NSLocalizedString("Use only this key for OX", comment: "PGP recipient choice") : NSLocalizedString("Use only this key for classic PGP", comment: "PGP recipient choice")
                alert.addAction(UIAlertAction(title: title, style: .default) { _ in
                    do { try self.store.chooseRecipients(account: key.account, jid: key.jid, format: format, fingerprints: [key.fingerprint]); self.reload() }
                    catch { self.show(error) }
                })
            }
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Copy fingerprint", comment: ""), style: .default) { _ in UIPasteboard.general.string = key.fingerprint });
        alert.addAction(UIAlertAction(title: NSLocalizedString(key.isVerified ? "Remove verification" : "I have verified this fingerprint", comment: ""), style: .default) { _ in
            do { try self.store.setVerification(account: key.account, jid: key.jid, fingerprint: key.fingerprint, value: !key.isVerified); OpenPGPArchiveStore.shared.retry(account: key.account) } catch { self.show(error) };
        });
        if own && store.fingerprints(account: key.account).contains(key.fingerprint) && key.canEncrypt {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Use this private key", comment: ""), style: .default) { _ in
                do { try self.store.activate(account: key.account, fingerprint: key.fingerprint) } catch { self.show(error) };
            });
        };
        alert.addAction(UIAlertAction(title: NSLocalizedString("Delete key…", comment: ""), style: .destructive) { _ in self.confirmDeletion(key) });
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        present(alert, animated: true);
    }
    private func confirmDeletion(_ key: OpenPGPKeyStore.PublicKey) {
        let privateKey = own && store.fingerprints(account: key.account).contains(key.fingerprint);
        if privateKey && store.active(account: key.account) == key.fingerprint {
            show(OpenPGPCrypto.Failure("Select another active private key before deleting this key.")); return;
        };
        let explanation = privateKey
            ? "Delete this private key and all of its old versions from this iPhone? Without a backup, messages encrypted to this key may become unreadable."
            : "Delete this public key and its personal confirmation from this iPhone? It stays excluded until you import it again.";
        let scope = own
            ? "This key will also be removed from your published key list when the account connects. Another device can publish it again."
            : "If the contact still publishes this deliberately deleted key, sending stays blocked until you import it again or the contact removes it.";
        let message = [key.jid, key.fingerprint, NSLocalizedString(explanation, comment: ""), NSLocalizedString(scope, comment: "")].joined(separator: "\n\n");
        let alert = UIAlertController(title: NSLocalizedString("Delete key", comment: ""), message: message, preferredStyle: .alert);
        if privateKey { alert.addTextField { $0.placeholder = NSLocalizedString("Type DELETE to confirm", comment: ""); $0.autocapitalizationType = .allCharacters; $0.autocorrectionType = .no } };
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        alert.addAction(UIAlertAction(title: NSLocalizedString("Delete key", comment: ""), style: .destructive) { _ in
            if privateKey && alert.textFields?.first?.text != "DELETE" { self.show(OpenPGPCrypto.Failure("Type DELETE to confirm private key deletion.")); return };
            self.work({
                try self.store.remove(account: key.account, jid: key.jid, fingerprint: key.fingerprint, includingPrivateKey: privateKey);
                return nil;
            }, onSuccess: {
                if self.own, let client = XmppService.instance.getClient(for: BareJID(key.account)), client.isConnected { self.publishDeletion(client: client) };
            });
        });
        present(alert, animated: true);
    }
    private func publishDeletion(client: XMPPClient) {
        busy = true; reload();
        OpenPGPService.shared.publishOwn(client: client) { result in
            DispatchQueue.main.async {
                self.busy = false; self.reload();
                if case .failure = result { self.show(OpenPGPCrypto.Failure("Deleted locally. The published key list could not be updated yet; try Publish public keys when connected.")) };
            };
        };
    }
    private func publicKeyOwner() {
        if let contact = contact { pickFile(.publicKey(contact)); return };
        let alert = UIAlertController(title: NSLocalizedString("Import public key", comment: ""), message: NSLocalizedString("Enter the XMPP address of the key owner. You can import your own public key or a contact's public key.", comment: ""), preferredStyle: .alert);
        alert.addTextField { $0.placeholder = "name@xmpp.de"; $0.keyboardType = .emailAddress; $0.autocapitalizationType = .none; $0.autocorrectionType = .no };
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        alert.addAction(UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .default) { _ in
            let value = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "";
            let parts = value.split(separator: "@", omittingEmptySubsequences: false);
            let jid = BareJID(value);
            let forbidden = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "/<>"));
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, value == jid.stringValue,
                  value.rangeOfCharacter(from: forbidden) == nil else { self.show(OpenPGPCrypto.Failure("Enter a bare XMPP address such as name@xmpp.de.")); return };
            self.pickFile(.publicKey(jid));
        });
        present(alert, animated: true);
    }
    private func fetch() {
        guard let account = account, let client = XmppService.instance.getClient(for: account), client.isConnected else { show(OpenPGPCrypto.Failure("Connect this account first.")); return };
        busy = true; reload();
        let owner = contact ?? account
        OpenPGPService.shared.fetch(client: client, jid: owner) { result in
            if owner != account {
                OpenPGPKeyserverSearch.shared.search(account: account.stringValue, jid: owner.stringValue, force: true) {
                    DispatchQueue.main.async { self.busy = false; self.reload() }
                }
            } else {
                DispatchQueue.main.async { self.busy = false; self.reload(); if case .failure(let error) = result { self.show(error) } }
            }
        };
    }
    private func publish() {
        guard let account = account, let client = XmppService.instance.getClient(for: account), client.isConnected else { show(OpenPGPCrypto.Failure("Connect this account first.")); return };
        confirm(NSLocalizedString("Publish your public OpenPGP keys on your XMPP account? Private keys stay on this device.", comment: "")) {
            self.busy = true; self.reload();
            OpenPGPService.shared.publishOwn(client: client) { result in
                DispatchQueue.main.async { self.busy = false; self.reload(); if case .failure(let error) = result { self.show(error) } };
            };
        };
    }
    private func pickFile(_ kind: ImportKind) {
        importing = kind;
        let picker = UIDocumentPickerViewController(documentTypes: ["public.data", "public.text"], in: .import);
        picker.delegate = self; present(picker, animated: true);
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if controller.documentPickerMode == .exportToService { cleanupExport(); return };
        guard let url = urls.first, let account = account else { return };
        let scoped = url.startAccessingSecurityScopedResource();
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() };
            // .import gives us a sandbox copy, which may contain an unprotected
            // private key. Remove that copy after reading; never a provider's file.
            if controller.documentPickerMode == .import && url.standardizedFileURL.path.hasPrefix(NSHomeDirectory() + "/") { try? FileManager.default.removeItem(at: url) };
        };
        do {
            guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 16 * 1024 * 1024 else { throw OpenPGPCrypto.Failure("Key file is too large") };
            let data = try OpenPGPChatKey.read(file: url);
            let kind = importing;
            if case .publicBundle = kind { openKeyCollection(data, publicOnly: true); return };
            if case .publicKey(let jid) = kind {
                previewPublicKey(data: data, account: account, jid: jid); return;
            };
            password(confirm: false) { password in
                self.work {
                    if case .backup = kind {
                        let result = try OpenPGPCrypto.execute(.init(operation: "restore", account: account.stringValue, password: password, data: data));
                        for key in result.secretKeys ?? [] { try self.store.addSecret(OpenPGPCrypto.execute(.init(operation: "importSecret", account: account.stringValue, key: key)), account: account.stringValue) };
                        for key in result.publicKeys ?? [] {
                            let inspected = try OpenPGPCrypto.execute(.init(operation: key.legacyOnly == true ? "inspectLegacy" : "inspect", account: key.jid, key: key.data));
                            try self.store.importPublic(inspected, account: account.stringValue, jid: key.jid, manuallyImported: key.manuallyImported ?? false, legacyOnly: key.legacyOnly == true);
                            // Old backups contained confirmed keys only. New
                            // backups distinguish automatic acceptance from a
                            // personal comparison, including explicit false.
                            if let fingerprint = inspected.fingerprint { try self.store.setVerification(account: account.stringValue, jid: key.jid, fingerprint: fingerprint, value: key.verified ?? true) };
                        };
                    } else {
                        // Adding a self-signed XMPP UID is an explicit import choice.
                        let result = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: account.stringValue, key: data, password: password, addIdentity: true));
                        try self.store.addSecret(result, account: account.stringValue);
                    };
                    OpenPGPArchiveStore.shared.retry(account: account.stringValue); return nil;
                };
            };
        } catch { show(error) };
    }
    private func previewPublicKey(data: Data, account: BareJID, jid: BareJID, onImported: (() -> Void)? = nil) {
        busy = true; reload();
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let ox = try? OpenPGPCrypto.execute(.init(operation: "inspect", account: jid.stringValue, key: data))
                let result = try ox ?? OpenPGPCrypto.execute(.init(operation: "inspectLegacy", key: data));
                guard let fingerprint = result.fingerprint else { throw OpenPGPCrypto.Failure("Invalid public key") };
                DispatchQueue.main.async {
                    self.busy = false; self.reload();
                    let message = [jid.stringValue, fingerprint, NSLocalizedString("Import this public key? You can optionally compare its fingerprint. No private key is imported.", comment: "")].joined(separator: "\n\n");
                    self.confirm(message) {
                        self.work({
                            try self.store.importPublic(result, account: account.stringValue, jid: jid.stringValue, legacyOnly: ox == nil);
                            OpenPGPArchiveStore.shared.retry(account: account.stringValue); return nil;
                        }, onSuccess: {
                            onImported?();
                            if result.canEncrypt { self.onPublicImport?() };
                            if self.contact == nil && jid != account && self.bundleKeys.isEmpty {
                                self.navigationController?.pushViewController(OpenPGPKeysViewController(account: account, contact: jid), animated: true);
                            };
                        });
                    };
                };
            } catch { DispatchQueue.main.async { self.busy = false; self.reload(); self.show(error) } };
        };
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { cleanupExport() }
    private func cleanupExport() { if let url = exportedFile { try? FileManager.default.removeItem(at: url) }; exportedFile = nil }
    private func password(confirm twice: Bool, context: String? = nil, completion: @escaping (String) -> Void) {
        let explanation = NSLocalizedString(twice ? "Use at least 12 characters. Store this password separately from the backup." : "Private key imports add a signed xmpp: identity for this account when missing. Leave the password empty for an unprotected key.", comment: "")
        let alert = UIAlertController(title: NSLocalizedString(twice ? "Backup password" : "Key password", comment: ""), message: [context, explanation].compactMap { $0 }.joined(separator: "\n\n"), preferredStyle: .alert);
        alert.addTextField { $0.isSecureTextEntry = true; $0.textContentType = .password };
        if twice { alert.addTextField { $0.isSecureTextEntry = true; $0.placeholder = NSLocalizedString("Repeat password", comment: "") } };
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        alert.addAction(UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .default) { _ in
            let password = alert.textFields?.first?.text ?? "";
            guard !twice || (password.count >= 12 && password == alert.textFields?.last?.text) else { self.show(OpenPGPCrypto.Failure("Use matching passwords with at least 12 characters")); return };
            completion(password);
        }); present(alert, animated: true);
    }
    private func confirm(_ text: String, action: @escaping () -> Void) {
        let alert = UIAlertController(title: "OpenPGP (OX)", message: text, preferredStyle: .alert);
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        alert.addAction(UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .default) { _ in action() });
        present(alert, animated: true);
    }
    private func work(_ task: @escaping () throws -> URL?) { work(task, onSuccess: nil) }
    private func work(_ task: @escaping () throws -> URL?, onSuccess: (() -> Void)?) {
        busy = true; reload();
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let export = try task();
                DispatchQueue.main.async {
                    self.busy = false; self.reload();
                    onSuccess?();
                    if let export = export {
                        self.exportedFile = export;
                        let picker = UIDocumentPickerViewController(urls: [export], in: .exportToService); picker.delegate = self;
                        self.present(picker, animated: true);
                    };
                };
            } catch { DispatchQueue.main.async { self.busy = false; self.reload(); self.show(error) } };
        };
    }
    private func show(_ error: Error) {
        let alert = UIAlertController(title: "OpenPGP (OX)", message: NSLocalizedString(error.localizedDescription, comment: ""), preferredStyle: .alert);
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); present(alert, animated: true);
    }
}

private final class OpenPGPImportContactController: UITableViewController, UISearchResultsUpdating {
    private let account: BareJID
    private let suggested: BareJID?
    private var contacts: [(jid: BareJID, name: String)] = []
    private var matches: [(jid: BareJID, name: String)] = []
    var onSelect: ((BareJID) -> Void)?
    init(account: BareJID, suggested: BareJID?) {
        self.account = account; self.suggested = suggested
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:suggested:)") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Associate key with contact", comment: "received public key owner")
        tableView.accessibilityIdentifier = "openPGPImportContactPicker"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        let items = DBRosterStore.instance.items(for: account).filter { !$0.annotations.contains { $0.type == "mix" } }
        contacts = items.filter { $0.jid.bareJid != account }.map { ($0.jid.bareJid, $0.name ?? $0.jid.stringValue) }
        if let suggested = suggested, suggested != account, !contacts.contains(where: { $0.jid == suggested }) {
            contacts.append((suggested, suggested.stringValue))
        }
        contacts.sort {
            if ($0.jid == suggested) != ($1.jid == suggested) { return $0.jid == suggested }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        matches = contacts
        let search = UISearchController(searchResultsController: nil)
        search.obscuresBackgroundDuringPresentation = false
        search.searchResultsUpdater = self
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
    }
    @objc private func cancel() { dismiss(animated: true) }
    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        matches = contacts.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.jid.stringValue.localizedCaseInsensitiveContains(query) }
        tableView.reloadData()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : matches.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { section == 0 ? account.stringValue : nil }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 { cell.textLabel?.text = NSLocalizedString("Enter XMPP address…", comment: "manual key owner") }
        else { cell.textLabel?.text = matches[indexPath.row].name; cell.detailTextLabel?.text = matches[indexPath.row].jid.stringValue }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 { onSelect?(matches[indexPath.row].jid); return }
        let alert = UIAlertController(title: NSLocalizedString("Enter XMPP address…", comment: "manual key owner"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "name@xmpp.de"; field.keyboardType = .emailAddress
            field.autocapitalizationType = .none; field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let value = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parts = value.split(separator: "@", omittingEmptySubsequences: false)
            let jid = BareJID(value)
            let forbidden = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "/<>"))
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, value == jid.stringValue,
                  value.rangeOfCharacter(from: forbidden) == nil, jid != self.account else {
                let error = UIAlertController(title: "OpenPGP (OX)", message: NSLocalizedString("Enter a contact's bare XMPP address, not your own account.", comment: "key owner validation"), preferredStyle: .alert)
                error.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); self.present(error, animated: true); return
            }
            self.onSelect?(jid)
        })
        present(alert, animated: true)
    }
}

final class OpenPGPGroupKeysViewController: UITableViewController {
    private let account: BareJID;
    private let members: [BareJID];
    init(account: BareJID, members: [BareJID]) {
        self.account = account; self.members = members.sorted { $0.stringValue < $1.stringValue };
        super.init(style: .grouped);
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:members:)") }
    override func viewDidLoad() { super.viewDidLoad(); title = NSLocalizedString("OpenPGP fingerprints", comment: "") }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { members.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
        cell.textLabel?.text = members[indexPath.row].stringValue; cell.textLabel?.numberOfLines = 0;
        cell.accessoryType = .disclosureIndicator; return cell;
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        navigationController?.pushViewController(OpenPGPKeysViewController(account: account, contact: members[indexPath.row]), animated: true);
    }
}
