import UIKit
import Martin
import Combine

/// The selected full JID, live session and peer identity are always explicit.
final class OTRSessionViewController: UITableViewController {
    private let account: BareJID
    private let peer: BareJID?
    private var subscriptions = Set<AnyCancellable>()
    init(account: BareJID, peer: BareJID? = nil) {
        self.account = account; self.peer = peer
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:peer:)") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString(peer == nil ? "OTR fingerprint" : "OTR session", comment: "OTR screen")
        tableView.accessibilityIdentifier = "otr-session-screen"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        NotificationCenter.default.publisher(for: OTRService.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.tableView.reloadData()
        }.store(in: &subscriptions)
        OTRService.shared.prepareIdentity(account: account)
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); tableView.reloadData() }
    override func numberOfSections(in tableView: UITableView) -> Int { peer == nil ? 1 : 3 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : (section == 1 ? 3 : 4) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        NSLocalizedString(section == 0 ? "My OTR fingerprint" : (section == 1 ? "OTR session" : "Verify identity"), comment: "OTR section")
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return account.stringValue }
        if section == 1 { return NSLocalizedString("OTR supports live one-to-one text chats. Both apps must be online. Group chats, attachments and message corrections are not supported in OTR. Sessions end when the connection is lost. Messages displayed on this iPhone remain in its local history; server archives cannot restore OTR messages.", comment: "OTR scope") }
        return NSLocalizedString("Compare fingerprints through a separate trusted channel, or verify a shared secret using SMP. Messages can be sent only after the peer identity has been confirmed.", comment: "OTR verification")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0; cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
        cell.textLabel?.adjustsFontForContentSizeCategory = true; cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.accessibilityIdentifier = "otr-\(path.section)-\(path.row)"
        let state = peer.map { OTRService.shared.snapshot(account: account, peer: $0) }
        switch (path.section, path.row) {
        case (0, _):
            cell.textLabel?.text = OTRKeyStore.shared.fingerprint(account: account.stringValue).map(OTRWirePolicy.formattedFingerprint) ?? OTRService.shared.identityError(account: account) ?? NSLocalizedString("Creating OTR identity…", comment: "OTR identity")
            cell.detailTextLabel?.text = NSLocalizedString("Stored only in this iPhone's Keychain", comment: "OTR key storage")
            cell.selectionStyle = .none
        case (1, 0):
            cell.textLabel?.text = state?.title
            cell.detailTextLabel?.text = state?.resource?.stringValue ?? peer?.stringValue
            cell.imageView?.image = BlabberIconStyle.image(systemName: state?.verified == true && state?.secure == true ? "checkmark.shield.fill" : "exclamationmark.shield")
            cell.imageView?.tintColor = state?.verified == true && state?.secure == true ? .systemGreen : .systemOrange
            cell.selectionStyle = .none
        case (1, 1): cell.textLabel?.text = NSLocalizedString("Choose device and start OTR", comment: "OTR action"); cell.accessoryType = .disclosureIndicator
        case (1, 2): cell.textLabel?.text = NSLocalizedString("End OTR session", comment: "OTR action"); cell.textLabel?.textColor = .systemRed
        case (2, 0):
            cell.textLabel?.text = state?.peerFingerprint.map(OTRWirePolicy.formattedFingerprint) ?? NSLocalizedString("Peer fingerprint not available yet", comment: "OTR fingerprint")
            cell.detailTextLabel?.text = NSLocalizedString("Peer OTR fingerprint", comment: "OTR fingerprint"); cell.selectionStyle = .none
        case (2, 1): cell.textLabel?.text = NSLocalizedString("I compared these fingerprints", comment: "OTR manual verification")
        case (2, 2): cell.textLabel?.text = NSLocalizedString(state?.smp == "answer" ? "Answer verification question" : "Verify with a shared secret", comment: "OTR SMP")
            cell.detailTextLabel?.text = state?.smp == "answer" ? state?.question : NSLocalizedString(state?.smp == "verified" ? "Shared secret verified" : (state?.smp == "failed" ? "Verification failed" : "SMP verifies the secret without sending it to the peer."), comment: "OTR SMP status")
        default: cell.textLabel?.text = NSLocalizedString("OTR session information", comment: "OTR information")
            cell.detailTextLabel?.text = NSLocalizedString("OTRv3 with OTRv2 compatibility · XEP-0364", comment: "OTR protocol")
            cell.selectionStyle = .none
        }
        if path.section == 2 && [1, 2].contains(path.row) { cell.isUserInteractionEnabled = state?.secure == true; cell.contentView.alpha = state?.secure == true ? 1 : 0.5 }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard let peer = peer else { return }
        let state = OTRService.shared.snapshot(account: account, peer: peer)
        switch (path.section, path.row) {
        case (1, 1):
            let resources = OTRService.shared.resources(account: account, peer: peer)
            guard !resources.isEmpty else { show(NSLocalizedString("No online device found. Ask your contact to connect their OTR app.", comment: "OTR resource")); return }
            if resources.count == 1 { OTRService.shared.start(account: account, resource: resources[0]); return }
            let picker = UIAlertController(title: NSLocalizedString("Choose OTR device", comment: "OTR resource"), message: peer.stringValue, preferredStyle: .actionSheet)
            for resource in resources {
                picker.addAction(UIAlertAction(title: resource.resource ?? resource.stringValue, style: .default) { _ in OTRService.shared.start(account: self.account, resource: resource) })
            }
            picker.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
            picker.popoverPresentationController?.sourceView = tableView
            picker.popoverPresentationController?.sourceRect = tableView.rectForRow(at: path)
            present(picker, animated: true)
        case (1, 2): OTRService.shared.end(account: account, peer: peer)
        case (2, 1):
            guard state.secure, let fingerprint = state.peerFingerprint else { return }
            let alert = UIAlertController(title: NSLocalizedString("Confirm OTR identity", comment: "OTR verification"), message: OTRWirePolicy.formattedFingerprint(fingerprint) + "\n\n" + NSLocalizedString("Have you compared this fingerprint with your contact through a trusted channel?", comment: "OTR verification"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
            alert.addAction(UIAlertAction(title: NSLocalizedString("Fingerprints match", comment: "OTR verification"), style: .default) { _ in OTRService.shared.confirmFingerprint(account: self.account, peer: peer, expected: fingerprint) })
            present(alert, animated: true)
        case (2, 2):
            guard state.secure else { return }
            let answer = state.smp == "answer"
            let alert = UIAlertController(title: NSLocalizedString("Verify OTR identity", comment: "OTR SMP"), message: answer ? state.question : NSLocalizedString("Choose a question whose answer only you and your contact know. The answer is not sent as a chat message.", comment: "OTR SMP"), preferredStyle: .alert)
            if !answer { alert.addTextField { $0.placeholder = NSLocalizedString("Question (optional)", comment: "OTR SMP") } }
            alert.addTextField { $0.placeholder = NSLocalizedString("Shared secret", comment: "OTR SMP"); $0.isSecureTextEntry = true; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
            alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
            alert.addAction(UIAlertAction(title: NSLocalizedString("Verify", comment: "OTR SMP"), style: .default) { [weak alert] _ in
                let secret = alert?.textFields?.last?.text ?? ""
                guard !secret.isEmpty else { return }
                OTRService.shared.authenticate(account: self.account, peer: peer, secret: secret, question: answer ? nil : alert?.textFields?.first?.text, answer: answer)
                alert?.textFields?.last?.text = nil
            })
            present(alert, animated: true)
        default: break
        }
    }
    private func show(_ message: String) {
        let alert = UIAlertController(title: "OTR", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); present(alert, animated: true)
    }
}
