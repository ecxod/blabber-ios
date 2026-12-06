import UIKit
import Martin

/// Every override is a deliberate per-contact, per-format key selection.
enum OpenPGPKeyConflictPresenter {
    static func presentIfVisible(_ error: Error, account: BareJID) {
        guard error is OpenPGPKeyStore.PublishedKeyConflict else { return }
        DispatchQueue.main.async {
            var host = UIApplication.shared.windows.first { $0.isKeyWindow }?.rootViewController
            while let next = host?.presentedViewController { host = next }
            if let host = host, host.viewIfLoaded?.window != nil { present(error, account: account, from: host) }
        }
    }
    @discardableResult
    static func present(_ error: Error, account: BareJID, from host: UIViewController, retry: (() -> Void)? = nil) -> Bool {
        guard let conflict = error as? OpenPGPKeyStore.PublishedKeyConflict else { return false }
        let empty = NSLocalizedString("None", comment: "PGP key selection")
        let message = conflict.jid + "\n\n" + String(format: NSLocalizedString("Still published, but deleted locally:\n%@\n\nImported keys selected for encryption:\n%@", comment: "key conflict dialog"), conflict.deleted.joined(separator: "\n"), conflict.selected.isEmpty ? empty : conflict.selected.joined(separator: "\n"))
        let alert = UIAlertController(title: NSLocalizedString("Choose OpenPGP keys", comment: "key conflict title"), message: message, preferredStyle: .alert)
        func apply(_ action: () throws -> Void, refresh: Bool) {
            do {
                try action()
                if refresh, let client = XmppService.instance.getClient(for: account), client.isConnected {
                    OpenPGPService.shared.fetch(client: client, jid: BareJID(conflict.jid)) { _ in
                        DispatchQueue.main.async { retry?() }
                    }
                } else { DispatchQueue.main.async { retry?() } }
            } catch {
                let failure = UIAlertController(title: NSLocalizedString("OpenPGP", comment: ""), message: error.localizedDescription, preferredStyle: .alert)
                failure.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
                host.present(failure, animated: true)
            }
        }
        if !conflict.imported.isEmpty {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Use only the imported keys", comment: "explicit PGP key selection"), style: .default) { _ in
                apply({ try OpenPGPKeyStore.shared.chooseRecipients(account: account.stringValue, jid: conflict.jid, format: conflict.format, fingerprints: conflict.imported) }, refresh: false)
            })
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Restore published keys and continue", comment: "restore PGP public keys"), style: .default) { _ in
            apply({ try OpenPGPKeyStore.shared.restorePublished(account: account.stringValue, jid: conflict.jid, fingerprints: conflict.deleted, format: conflict.format) }, refresh: true)
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        host.present(alert, animated: true)
        return true
    }
}
