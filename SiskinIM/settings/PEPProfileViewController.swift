import UIKit
import Martin
import Combine
import CryptoKit

/// A focused PEP profile editor. It never writes arbitrary PEP nodes (OMEMO,
/// OpenPGP keys and bookmarks have their own managers).
final class PEPProfileViewController: UITableViewController, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let account: BareJID
    private let avatar = UIImageView()
    private var metadata: PEPUserAvatarModule.Info?
    private var pending: [PEPUserAvatarModule.Avatar]?
    private var busy = false
    private var status = ""
    private var request = UUID()

    init(account: BareJID) { self.account = account; super.init(style: .grouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("PEP profile and avatar", comment: "profile editor")
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString("Publish", comment: "profile action"), style: .done, target: self, action: #selector(publish))
        avatar.contentMode = .scaleAspectFit
        avatar.frame.size = CGSize(width: 72, height: 72)
        avatar.layer.cornerRadius = 12
        avatar.clipsToBounds = true
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(loadProfile), for: .valueChanged)
        loadProfile()
    }

    private func refresh() {
        navigationItem.rightBarButtonItem?.isEnabled = pending != nil && !busy
        tableView.reloadData()
    }

    private func resized(_ image: UIImage, maximum: CGFloat) -> UIImage {
        let factor = min(1, maximum / max(1, max(image.size.width, image.size.height)))
        let size = CGSize(width: max(1, floor(image.size.width * factor)), height: max(1, floor(image.size.height * factor)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1 // Bound actual pixels, including photos from Retina assets.
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    @objc private func loadProfile() {
        guard !busy else { refreshControl?.endRefreshing(); return }
        guard let client = XmppService.instance.getClient(for: account), client.isConnected,
              client.module(.pepUserAvatar).isPepAvailable else {
            status = NSLocalizedString("Connect this account to a server with PEP support.", comment: "PEP unavailable")
            refreshControl?.endRefreshing(); refresh(); return
        }
        guard pending == nil else {
            status = NSLocalizedString("Preview only. Tap Publish to update your PEP avatar.", comment: "profile publication status")
            refreshControl?.endRefreshing(); refresh(); return
        }
        let token = UUID(); request = token
        status = NSLocalizedString("Loading…", comment: "")
        refresh()
        client.module(.pepUserAvatar).retrieveAvatarMetadata(from: account, fireEvents: false) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, self.request == token else { return }
                self.refreshControl?.endRefreshing()
                switch result {
                case .success(let info):
                    self.metadata = info
                    self.status = NSLocalizedString("Avatar published through PEP (XEP-0084).", comment: "PEP status")
                    if self.pending == nil {
                        client.module(.pepUserAvatar).retrieveAvatar(from: self.account, itemId: info.id) { [weak self] result in
                            DispatchQueue.main.async {
                                guard let self = self, self.request == token, self.pending == nil,
                                      case .success((_, let data)) = result,
                                      Insecure.SHA1.hash(data: data).map({ String(format: "%02x", $0) }).joined() == info.id else { return }
                                self.avatar.image = UIImage(data: data)
                            }
                        }
                    }
                case .failure(let error):
                    self.status = error.errorCondition == .item_not_found
                        ? NSLocalizedString("No PEP avatar published yet.", comment: "PEP status") : error.localizedDescription
                }
                self.refresh()
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 4 }
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { indexPath.row == 1 ? 96 : UITableView.automaticDimension }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        status + "\n\n" + NSLocalizedString("Your avatar is published on your XMPP account's PEP service and can be retrieved by other clients according to the server's access rules. Selecting a photo only creates a preview; Publish sends it to the server. Image metadata is removed when resizing.", comment: "PEP profile explanation")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.numberOfLines = 0
        cell.selectionStyle = .none
        switch indexPath.row {
        case 0:
            cell.textLabel?.text = NSLocalizedString("Account", comment: "")
            cell.detailTextLabel?.text = account.stringValue
        case 1:
            cell.textLabel?.text = NSLocalizedString("Avatar", comment: "")
            cell.accessoryView = avatar
        case 2:
            cell.textLabel?.text = NSLocalizedString("Choose avatar…", comment: "profile action")
            cell.textLabel?.textColor = busy ? .secondaryLabel : view.tintColor
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
        default:
            cell.textLabel?.text = "PEP · XEP-0084"
            cell.detailTextLabel?.text = ["urn:xmpp:avatar:data", "urn:xmpp:avatar:metadata", metadata?.mimeType, metadata?.id].compactMap { $0 }.joined(separator: "\n")
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row == 2, !busy else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true
        picker.delegate = self
        present(picker, animated: true)
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage else { return }
        let png = resized(image, maximum: 48)
        guard let pngData = png.pngData() else { return }
        var items = [PEPUserAvatarModule.Avatar(data: pngData, mimeType: "image/png", width: Int(png.size.width), height: Int(png.size.height))]
        for maximum in [CGFloat(256), CGFloat(128)] {
            let jpeg = resized(image, maximum: maximum)
            if let data = jpeg.jpegData(compressionQuality: 0.75), data.count <= 32000 {
                items.insert(.init(data: data, mimeType: "image/jpeg", width: Int(jpeg.size.width), height: Int(jpeg.size.height)), at: 0)
                break
            }
        }
        pending = items
        avatar.image = image
        status = NSLocalizedString("Preview only. Tap Publish to update your PEP avatar.", comment: "profile publication status")
        refresh()
    }
    @objc private func publish() {
        guard !busy, let items = pending else { return }
        guard let client = XmppService.instance.getClient(for: account), client.isConnected,
              client.module(.pepUserAvatar).isPepAvailable else { loadProfile(); return }
        busy = true
        status = NSLocalizedString("Publishing…", comment: "profile status")
        refresh()
        client.module(.pepUserAvatar).publishAvatar(avatar: items) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false
                switch result {
                case .success:
                    self.pending = nil
                    if let image = items.first, let data = image.data {
                        let hash = AvatarManager.instance.storeAvatar(data: data)
                        AvatarManager.instance.updateAvatar(hash: hash, forType: .pepUserAvatar, forJid: self.account, on: self.account)
                    }
                    self.loadProfile()
                case .failure(let error): self.status = error.localizedDescription; self.refresh()
                }
            }
        }
    }
}
