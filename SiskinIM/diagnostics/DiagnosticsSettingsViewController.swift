import UIKit

final class DiagnosticsSettingsViewController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Call diagnostics", comment: "settings title")
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Sends technical call states and error codes to our server sentry.zp1.net. No messages, contact addresses, keys, passwords, audio or video are included. Automatic screen and network recording are disabled. Crash reports remain available through TestFlight.", comment: "diagnostics explanation")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        if indexPath.row == 0 {
            cell.textLabel?.text = NSLocalizedString("Send call diagnostics", comment: "settings switch")
            let toggle = UISwitch()
            toggle.isOn = CallDiagnostics.enabled
            toggle.accessibilityIdentifier = "callDiagnosticsEnabled"
            toggle.addTarget(self, action: #selector(toggleChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        } else {
            cell.textLabel?.text = NSLocalizedString("Send diagnostic test", comment: "settings action")
            cell.accessibilityIdentifier = "sendCallDiagnosticTest"
            cell.textLabel?.textColor = CallDiagnostics.enabled ? view.tintColor : .secondaryLabel
        }
        return cell
    }

    @objc private func toggleChanged(_ sender: UISwitch) {
        CallDiagnostics.setEnabled(sender.isOn)
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row == 1, CallDiagnostics.enabled else { return }
        CallDiagnostics.report(.diagnosticTest, trace: CallDiagnosticTrace(incoming: false, video: false))
        let alert = UIAlertController(title: NSLocalizedString("Diagnostic test queued", comment: "alert title"), message: NSLocalizedString("Check project 47 on sentry.zp1.net for diagnosticTest. Delivery requires a network connection.", comment: "diagnostic test feedback"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button"), style: .default))
        present(alert, animated: true)
    }
}
