import UIKit

/// Retained for source compatibility; no switch can enable telemetry in 7.5.
final class DiagnosticsSettingsViewController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Call diagnostics", comment: "")
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 0 }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Automatic call diagnostics are disabled in this version.", comment: "")
    }
}
