import UIKit
import Combine
import Shared
import Martin

/// Shared capability report for diagnostics and reviewed account onboarding.
final class ServerAnalysisViewController: UITableViewController {
    private var onboardingCreated = false
    private var onboardingDisableTLS13 = false
    private var onboardingAccount: String?
    private var onboardingPassword: String?
    private var onboardingEndpoint: SocketConnectorNetwork.Endpoint?
    private var onboardingResource: String?
    private var onAdd: (() throws -> Void)?
    private let addButton = UIButton(type: .system)
    private let probe = ServerAnalysisProbe()
    private var displayedReport: ServerAnalysisReport?
    private var account: BareJID?
    private var didStartAccountCheck = false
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

    init(account: BareJID) {
        super.init(style: .insetGrouped)
        self.account = account
    }

    init(account: BareJID, password: String, endpoint: SocketConnectorNetwork.Endpoint?, resource: String?, created: Bool = false, disableTLS13: Bool = false, onAdd: @escaping () throws -> Void) {
        super.init(style: .insetGrouped)
        onboardingCreated = created
        onboardingDisableTLS13 = disableTLS13
        onboardingAccount = account.stringValue
        onboardingPassword = password
        onboardingEndpoint = endpoint
        onboardingResource = resource
        self.onAdd = onAdd
        targetField.text = account.stringValue
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString(account == nil ? "Server compatibility" : "Server features", comment: "server check title")
        tableView.accessibilityIdentifier = "server-analysis-report"
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120
        let explanation = UILabel()
        explanation.numberOfLines = 0
        explanation.font = .preferredFont(forTextStyle: .subheadline)
        explanation.adjustsFontForContentSizeCategory = true
        explanation.text = NSLocalizedString("Check any XMPP server. For account features, optionally sign in with an existing account. The password is sent directly to that server over verified TLS and is not saved. This check does not create an account or enable an external account for regular use.", comment: "server check introduction")
        if let account = account {
            explanation.text = account.stringValue + "\n\n" + NSLocalizedString("Blabber compares your server's capabilities with the features used by this app. The check uses your signed-in account; you do not need to enter your password again.", comment: "server capabilities introduction")
        }
        if let account = onboardingAccount {
            explanation.text = account + "\n\n" + NSLocalizedString("Review server support before adding this account. Missing features are listed below. Background notifications on other servers are currently unavailable through Blabber's gateway.", comment: "account onboarding report")
            if onboardingCreated { explanation.text = account + "\n\n" + NSLocalizedString("The account has been created on the server. It is not saved in Blabber until you add it below. Review missing features before adding it. Cancelling leaves the server account intact.", comment: "account onboarding report") }
            addButton.setTitle(NSLocalizedString("Add this account", comment: "account onboarding"), for: .normal)
            addButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
            addButton.accessibilityIdentifier = "onboarding-confirm-account"
            addButton.addTarget(self, action: #selector(addAccount), for: .touchUpInside)
            addButton.frame = CGRect(x: 0, y: 0, width: 320, height: 64)
            tableView.tableFooterView = addButton
        }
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
        stack.addArrangedSubview(explanation)
        if account == nil && onboardingAccount == nil {
            stack.addArrangedSubview(targetField)
            stack.addArrangedSubview(passwordField)
        }
        stack.addArrangedSubview(checkButton)
        stack.addArrangedSubview(activity)
        header.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: header.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -12)
        ])
        tableView.tableHeaderView = header
        probe.$report.receive(on: DispatchQueue.main).sink { [weak self] report in
            guard let self = self else { return }
            // Keep section counts, rows and taps on the same snapshot while replies arrive.
            self.displayedReport = report
            self.tableView.reloadData()
            self.refreshControls()
        }.store(in: &subscriptions)
        probe.$isRunning.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshControls() }.store(in: &subscriptions)
        refreshControls()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if (account != nil || onboardingAccount != nil) && !didStartAccountCheck {
            didStartAccountCheck = true
            start()
        }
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
        addButton.isEnabled = !running && canAdd

        checkButton.isEnabled = !running && (account != nil || ServerAnalysisReport.Target(targetField.text ?? "") != nil)
        targetField.isEnabled = !running
        passwordField.isEnabled = !running
        navigationItem.rightBarButtonItem = running ? stopButton : shareButton
        shareButton.isEnabled = probe.report != nil
        if running { activity.startAnimating() } else { activity.stopAnimating() }
    }

    private var canAdd: Bool {
        guard onAdd != nil, let report = displayedReport else { return false }
        return report.completed && !report.cancelled && !report.timedOut && report.secureConnection == true && report.authenticated == true && report.serverFeatures != nil
    }
    @objc private func addAccount() {
        guard canAdd else { return }
        do {
            try onAdd?()
            onboardingPassword = nil
            onAdd = nil
            probe.cancel()
        } catch {
            let alert = UIAlertController(title: NSLocalizedString("Error", comment: ""), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
            present(alert, animated: true)
        }
    }
    @objc private func start() {
        if let account = onboardingAccount, let password = onboardingPassword, let target = ServerAnalysisReport.Target(account) {
            probe.start(target: target, password: password, tlsProvider: onboardingDisableTLS13 ? SSLProcessorProvider(supportedTlsVersions: TLSVersion.TLSv1_2...TLSVersion.TLSv1_2) : SSLProcessorProvider(), endpoint: onboardingEndpoint, resource: onboardingResource)
            return
        }
        if let account = account {
            probe.start(account: account, client: XmppService.instance.getClient(for: account))
            return
        }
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

    override func numberOfSections(in tableView: UITableView) -> Int {
        guard let report = displayedReport else { return 0 }
        return 1 + report.featureGroups.count
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let report = displayedReport else { return 0 }
        return section == 0 ? 1 : report.featureGroups[section - 1].items.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let report = displayedReport else { return nil }
        return section == 0 ? NSLocalizedString("At a glance", comment: "server compatibility summary") : report.featureGroups[section - 1].group.title
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        if displayedReport?.timedOut == true { return NSLocalizedString("The check timed out. Unanswered checks are not proof of missing server support.", comment: "server check timeout") }
        if displayedReport?.cancelled == true { return NSLocalizedString("Check cancelled. The report contains partial results.", comment: "server check cancellation") }
        return NSLocalizedString("Green means the server advertises the required capability. Red means a requirement is missing; orange means limited support. A question mark means the check is inconclusive. Uploads, calls and notification delivery are not tested here.", comment: "server capabilities legend")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let report = displayedReport!
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if indexPath.section == 0 {
            cell.accessibilityIdentifier = "server-analysis-summary"
            cell.textLabel?.text = probe.isRunning ? NSLocalizedString("Checking server…", comment: "server capabilities progress") : report.target.domain
            cell.detailTextLabel?.text = report.summary
            cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
            cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
            for label in [cell.textLabel, cell.detailTextLabel] {
                label?.numberOfLines = 0
                label?.adjustsFontForContentSizeCategory = true
            }
            cell.selectionStyle = .none
            return cell
        }
        let item = report.featureGroups[indexPath.section - 1].items[indexPath.row]
        cell.accessibilityIdentifier = "server-analysis-" + item.id
        cell.textLabel?.text = item.title
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.text = item.status.title + "\n" + item.explanation
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        let symbol: String
        let color: UIColor
        switch item.status {
        case .verified: symbol = "checkmark.circle.fill"; color = .systemGreen
        case .advertised: symbol = "checkmark.circle.fill"; color = .systemGreen
        case .limited: symbol = "exclamationmark.triangle.fill"; color = .systemOrange
        case .unavailable: symbol = "xmark.circle.fill"; color = .systemRed
        case .unknown: symbol = "questionmark.circle"; color = .secondaryLabel
        }
        cell.imageView?.image = BlabberIconStyle.image(systemName: symbol)
        cell.imageView?.tintColor = color
        cell.accessoryType = .detailButton
        cell.accessibilityValue = item.status.title
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard let report = displayedReport, indexPath.section > 0 else { return }
        let item = report.featureGroups[indexPath.section - 1].items[indexPath.row]
        let alert = UIAlertController(title: item.title, message: item.protocols.joined(separator: ", ") + "\n\n" + item.detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Close", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
}
