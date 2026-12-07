import UIKit
import Martin

/// Private account data, separate from the contact's public profile/roster name.
final class PrivateContactDetailsViewController: UIViewController, UITextViewDelegate {
    private let client: XMPPClient
    private let jid: BareJID
    private let service: RosterNotesService
    private let scroll = UIScrollView()
    private let phone = UITextField()
    private let email = UITextField()
    private let address = UITextView()
    private let notes = UITextView()
    private let status = UILabel()
    private let reload = UIButton(type: .system)
    private var originalNote: String?
    private var originalDetails: PrivateContactDetails?
    private var busy = false
    private var request = UUID()

    init(client: XMPPClient, jid: BareJID) {
        self.client = client
        self.jid = jid
        service = RosterNotesService(client: client)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(client:jid:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Personal contact details", comment: "private contact editor")
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(save))
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        ])
        let identity = UILabel()
        identity.text = jid.stringValue
        identity.font = .preferredFont(forTextStyle: .headline)
        identity.numberOfLines = 0
        stack.addArrangedSubview(identity)
        let explanation = UILabel()
        explanation.text = NSLocalizedString("These are your private notes and contact details, saved on your own XMPP account. They are not sent to this contact and do not change their public profile.", comment: "private contact explanation")
        explanation.font = .preferredFont(forTextStyle: .footnote)
        explanation.textColor = .secondaryLabel
        explanation.numberOfLines = 0
        stack.addArrangedSubview(explanation)

        phone.keyboardType = .phonePad
        email.keyboardType = .emailAddress
        email.autocapitalizationType = .none
        email.autocorrectionType = .no
        for (key, field, identifier) in [("Phone number", phone, "private-contact-phone"), ("Email address", email, "private-contact-email")] {
            heading(key, in: stack)
            field.borderStyle = .roundedRect
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.accessibilityLabel = NSLocalizedString(key, comment: "private contact field")
            field.accessibilityIdentifier = identifier
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            field.addTarget(self, action: #selector(changed), for: .editingChanged)
            stack.addArrangedSubview(field)
        }
        for (key, field, identifier, height) in [("Postal address", address, "private-contact-address", CGFloat(100)), ("Personal notes", notes, "private-contact-notes", CGFloat(180))] {
            heading(key, in: stack)
            field.backgroundColor = .secondarySystemGroupedBackground
            field.textColor = .label
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.layer.cornerRadius = 10
            field.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
            field.accessibilityLabel = NSLocalizedString(key, comment: "private contact field")
            field.accessibilityIdentifier = identifier
            field.heightAnchor.constraint(equalToConstant: height).isActive = true
            field.delegate = self
            stack.addArrangedSubview(field)
        }
        let done = UIToolbar()
        done.sizeToFit()
        done.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(hideKeyboard))]
        for field in [phone, email] { field.inputAccessoryView = done }
        for field in [address, notes] { field.inputAccessoryView = done }
        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .secondaryLabel
        status.numberOfLines = 0
        status.accessibilityIdentifier = "private-contact-status"
        stack.addArrangedSubview(status)
        reload.setTitle(NSLocalizedString("Reload", comment: "private contact retry"), for: .normal)
        reload.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        reload.addTarget(self, action: #selector(reloadPressed), for: .touchUpInside)
        stack.addArrangedSubview(reload)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func heading(_ key: String, in stack: UIStackView) {
        let label = UILabel()
        label.text = NSLocalizedString(key, comment: "private contact field")
        label.font = .preferredFont(forTextStyle: .headline)
        label.numberOfLines = 0
        stack.addArrangedSubview(label)
    }

    private var details: PrivateContactDetails {
        PrivateContactDetails(phone: phone.text ?? "", email: email.text ?? "", address: address.text ?? "")
    }

    private var dirty: Bool {
        guard let originalNote = originalNote, let originalDetails = originalDetails else { return false }
        return notes.text != originalNote || details != originalDetails
    }

    @objc private func changed() {
        navigationItem.rightBarButtonItem?.isEnabled = !busy && dirty
    }

    func textViewDidChange(_ textView: UITextView) { changed() }

    private func setBusy(_ value: Bool) {
        busy = value
        navigationItem.leftBarButtonItem?.isEnabled = !value
        let editable = !value && originalNote != nil && originalDetails != nil
        phone.isEnabled = editable
        email.isEnabled = editable
        notes.isEditable = editable
        address.isEditable = editable
        reload.isEnabled = !value
        changed()
    }

    private func load() {
        guard client.isConnected else { failed(XMPPError.remote_server_timeout); return }
        let token = UUID()
        request = token
        setBusy(true)
        status.text = NSLocalizedString("Loading…", comment: "")
        reload.isHidden = true
        service.load { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, self.request == token else { return }
                switch result {
                case .failure(let error): self.failed(error)
                case .success(let storage):
                    let note = RosterNotes.text(in: storage, for: self.jid)
                    self.service.loadDetails { [weak self] result in
                        DispatchQueue.main.async {
                            guard let self = self, self.request == token else { return }
                            switch result {
                            case .failure(let error): self.failed(error)
                            case .success(let storage):
                                let details = PrivateContactDetails.read(from: storage, for: self.jid)
                                self.originalNote = note
                                self.originalDetails = details
                                self.notes.text = note
                                self.phone.text = details.phone
                                self.email.text = details.email
                                self.address.text = details.address
                                self.status.text = nil
                                self.setBusy(false)
                            }
                        }
                    }
                }
            }
        }
    }

    @objc private func reloadPressed() {
        guard dirty else { load(); return }
        let alert = UIAlertController(title: title, message: NSLocalizedString("Discard your edits and reload the saved contact details?", comment: "private contact reload confirmation"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Reload", comment: ""), style: .destructive) { [weak self] _ in self?.load() })
        present(alert, animated: true)
    }

    @objc private func cancel() {
        guard !busy else { return }
        guard dirty else { navigationController?.popViewController(animated: true); return }
        let alert = UIAlertController(title: title, message: NSLocalizedString("Discard your unsaved contact details?", comment: "private contact discard confirmation"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Discard", comment: ""), style: .destructive) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }

    @objc private func save() {
        guard !busy, let original = originalNote, originalDetails != nil else { return }
        guard client.isConnected else { failed(XMPPError.remote_server_timeout); return }
        view.endEditing(true)
        let note = notes.text ?? ""
        setBusy(true)
        status.text = NSLocalizedString("Saving…", comment: "")
        if note == original { saveDetails(); return }
        service.save(note, for: jid, original: original) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error): self.failed(error)
                case .success(let storage):
                    self.originalNote = RosterNotes.text(in: storage, for: self.jid)
                    self.notes.text = self.originalNote
                    self.saveDetails()
                }
            }
        }
    }

    private func saveDetails() {
        guard let original = originalDetails else { return }
        let value = details
        guard value != original else { saved(); return }
        service.saveDetails(value, for: jid, original: original) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error): self.failed(error)
                case .success:
                    self.originalDetails = value
                    self.saved()
                }
            }
        }
    }

    private func saved() {
        setBusy(false)
        status.text = NSLocalizedString("Saved", comment: "private contact saved")
        if navigationController?.topViewController === self { navigationController?.popViewController(animated: true) }
    }

    private func failed(_ error: Error) {
        setBusy(false)
        status.text = NSLocalizedString("The contact details could not be fully loaded or saved. Your edits remain here.", comment: "private contact failure") + "\n" + error.localizedDescription
        reload.isHidden = false
        UIAccessibility.post(notification: .announcement, argument: status.text)
    }

    @objc private func hideKeyboard() { view.endEditing(true) }

    @objc private func keyboardChanged(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let overlap = view.bounds.intersection(view.convert(frame, from: nil)).height
        scroll.contentInset.bottom = max(0, overlap - view.safeAreaInsets.bottom)
        scroll.verticalScrollIndicatorInsets.bottom = scroll.contentInset.bottom
        if let field = ([phone, email, address, notes] as [UIView]).first(where: { $0.isFirstResponder }) {
            scroll.scrollRectToVisible(field.convert(field.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: true)
        }
    }
}
