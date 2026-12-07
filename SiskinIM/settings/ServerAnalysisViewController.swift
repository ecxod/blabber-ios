import UIKit
import Combine
import Shared

/// A separate diagnostics screen; it does not add or migrate accounts.
final class ServerAnalysisViewController: UITableViewController {
    private let probe = ServerAnalysisProbe()
    private var subscriptions = Set<AnyCancellable>()
    private let targetField = UITextField()
    private let passwordField = UITextField()
    private let checkButton = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .medium)
    private let header = UIView()
    private let stack = UIStackView()
    private lazy var shareButton = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareReport))
    private lazy var stopButton = UIBarButtonItem(title: NSLocalizedString("Cancel", comment: ""), style: .plain, target: self, action: #selector(stop))

    init(target: String = "") {
        super.init(style: .insetGrouped)
        targetField.text = target
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Server compatibility", comment: "server check title")
        tableView.accessibilityIdentifier = "server-analysis-report"
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120
        let explanation = UILabel()
        explanation.numberOfLines = 0
        explanation.font = .preferredFont(forTextStyle: .subheadline)
        explanation.adjustsFontForContentSizeCategory = true
        explanation.text = NSLocalizedString("Check any XMPP server. For account features, optionally sign in with an existing account. The password is sent directly to that server over verified TLS and is not saved. This check does not create an account or enable an external account for regular use.", comment: "server check introduction")
        targetField.placeholder = NSLocalizedString("Server or account, e.g. user@jabber.de", comment: "server check input")
        targetField.accessibilityIdentifier = "server-analysis-target"
        targetField.accessibilityLabel = targetField.placeholder
        targetField.keyboardType = .emailAddress
        passwordField.placeholder = NSLocalizedString("Password (optional)", comment: "server check input")
        passwordField.accessibilityIdentifier = "server-analysis-password"
        passwordField.accessibilityLabel = passwordField.placeholder
        passwordField.isSecureTextEntry = true
        passwordField.textContentType = .password
        for field in [targetField, passwordField] {
            field.borderStyle = .roundedRect
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            field.addTarget(self, action: #selector(inputChanged(_:)), for: .editingChanged)
        }
        checkButton.setTitle(NSLocalizedString("Check server", comment: "server check button"), for: .normal)
        checkButton.accessibilityIdentifier = "server-analysis-start"
        checkButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        checkButton.titleLabel?.adjustsFontForContentSizeCategory = true
        checkButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        checkButton.addTarget(self, action: #selector(start), for: .touchUpInside)
        activity.hidesWhenStopped = true
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [explanation, targetField, passwordField, checkButton, activity] { stack.addArrangedSubview(view) }
        header.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: header.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -12)
        ])
        tableView.tableHeaderView = header
        probe.$report.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.tableView.reloadData()
            self?.refreshControls()
        }.store(in: &subscriptions)
        probe.$isRunning.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshControls() }.store(in: &subscriptions)
        refreshControls()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        let height = header.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        if header.frame.width != width || abs(header.frame.height - height) > 1 {
            header.frame = CGRect(x: 0, y: 0, width: width, height: height)
            tableView.tableHeaderView = header
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true { probe.cancel() }
    }

    deinit { probe.cancel() }

    @objc private func inputChanged(_ sender: UITextField) {
        if sender === targetField { passwordField.text = nil }
        if probe.report != nil { probe.reset() }
        refreshControls()
    }

    private func refreshControls() {
        let running = probe.isRunning
        checkButton.isEnabled = !running && ServerAnalysisReport.Target(targetField.text ?? "") != nil
        targetField.isEnabled = !running
        passwordField.isEnabled = !running
        navigationItem.rightBarButtonItem = running ? stopButton : shareButton
        shareButton.isEnabled = probe.report != nil
        if running { activity.startAnimating() } else { activity.stopAnimating() }
    }

    @objc private func start() {
        guard let target = ServerAnalysisReport.Target(targetField.text ?? "") else { return }
        let password = passwordField.text ?? ""
        if !password.isEmpty && target.account == nil {
            let alert = UIAlertController(title: NSLocalizedString("Account required", comment: "server check login"), message: NSLocalizedString("Enter the full XMPP address for a test sign-in, or leave the password empty for the public check.", comment: "server check login"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
            present(alert, animated: true)
            return
        }
        view.endEditing(true)
        probe.start(target: target, password: password, tlsProvider: SSLProcessorProvider(supportedTlsVersions: TLSVersion.TLSv1_2...TLSVersion.TLSv1_3))
        passwordField.text = nil
    }

    @objc private func stop() { probe.cancel(); tableView.reloadData() }

    @objc private func shareReport() {
        guard let report = probe.report else { return }
        let sheet = UIActivityViewController(activityItems: [report.text], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = shareButton
        present(sheet, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { probe.report == nil ? 0 : 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { probe.report?.items.count ?? 0 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { probe.report?.target.domain }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if probe.report?.timedOut == true { return NSLocalizedString("The check timed out. Unanswered checks are not proof of missing server support.", comment: "server check timeout") }
        if probe.report?.cancelled == true { return NSLocalizedString("Check cancelled. The report contains partial results.", comment: "server check cancellation") }
        return NSLocalizedString("A server advertisement is not a successful upload, call or push delivery. These practical tests, room permissions and the other client's capabilities need separate checks.", comment: "server check limits")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = probe.report!.items[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.accessibilityIdentifier = "server-analysis-" + item.id
        cell.textLabel?.text = item.title
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.text = item.status.title + "\n" + item.detail
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        let symbol: String
        let color: UIColor
        switch item.status {
        case .verified: symbol = "checkmark.circle.fill"; color = .systemGreen
        case .advertised: symbol = "info.circle.fill"; color = .systemBlue
        case .limited: symbol = "exclamationmark.triangle.fill"; color = .systemOrange
        case .unavailable: symbol = "xmark.circle.fill"; color = .systemRed
        case .unknown: symbol = "questionmark.circle"; color = .secondaryLabel
        }
        cell.imageView?.image = BlabberIconStyle.image(systemName: symbol)
        cell.imageView?.tintColor = color
        cell.accessoryType = item.protocols.isEmpty ? .none : .detailButton
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard let report = probe.report else { return }
        let item = report.items[indexPath.row]
        let alert = UIAlertController(title: item.title, message: item.protocols.joined(separator: ", ") + "\n\n" + item.detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Close", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
}
