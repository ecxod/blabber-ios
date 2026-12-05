import UIKit

final class GroupNameAppearanceViewController: UITableViewController {
    let account: String
    let identity: String
    let nickname: String
    private var colors: GroupNameAppearance.Colors
    private var editingForeground = true

    init(account: String, identity: String, nickname: String) {
        self.account = account
        self.identity = identity
        self.nickname = nickname
        colors = GroupNameAppearance.colors(account: account, identity: identity, traits: .current)
        super.init(style: .grouped)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("My name colors", comment: "group name settings")
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 4 }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Name colors are stored on this device. Automatic colors stay consistent for each participant. Text and background always have at least 4.5:1 contrast; the other color is adjusted when necessary. These colors do not change the message bubble.", comment: "name color explanation")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        if indexPath.row == 0 {
            let preview = UILabel()
            preview.text = "  \(nickname)  "
            preview.font = .preferredFont(forTextStyle: .headline)
            preview.textColor = colors.foreground
            preview.backgroundColor = colors.background
            preview.layer.cornerRadius = 5
            preview.clipsToBounds = true
            preview.sizeToFit()
            preview.frame.size.width = min(preview.frame.width, max(100, tableView.bounds.width * 0.55))
            preview.lineBreakMode = .byTruncatingTail
            preview.accessibilityIdentifier = "groupNameColorPreview"
            cell.textLabel?.text = NSLocalizedString("Preview", comment: "color preview")
            cell.accessoryView = preview
            cell.selectionStyle = .none
        } else {
            let title = indexPath.row == 1 ? "Name color" : (indexPath.row == 2 ? "Name background" : "Automatic colors")
            cell.textLabel?.text = NSLocalizedString(title, comment: "name color setting")
            cell.accessoryType = indexPath.row < 3 ? .disclosureIndicator : .none
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.row == 3 {
            GroupNameAppearance.save(nil, account: account, identity: identity)
            colors = GroupNameAppearance.colors(account: account, identity: identity, traits: traitCollection)
            tableView.reloadData()
        } else if indexPath.row == 1 || indexPath.row == 2 {
            editingForeground = indexPath.row == 1
            if #available(iOS 14.0, *) {
                let picker = UIColorPickerViewController()
                picker.supportsAlpha = false
                picker.selectedColor = editingForeground ? colors.foreground : colors.background
                picker.delegate = self
                present(picker, animated: true)
            } else {
                let picker = UIAlertController(title: NSLocalizedString("Choose color", comment: "color picker"), message: nil, preferredStyle: .actionSheet)
                for (title, color) in [("Blue", UIColor.systemBlue), ("Green", .systemGreen), ("Orange", .systemOrange), ("Purple", .systemPurple), ("Black", .black), ("White", .white)] {
                    picker.addAction(UIAlertAction(title: NSLocalizedString(title, comment: "color name"), style: .default) { _ in self.select(color) })
                }
                picker.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
                picker.popoverPresentationController?.sourceView = tableView
                picker.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
                present(picker, animated: true)
            }
        }
    }
    private func select(_ color: UIColor) {
        if editingForeground { colors.foreground = color } else { colors.background = color }
        colors = GroupNameAppearance.readable(colors, preserveForeground: editingForeground)
        GroupNameAppearance.save(colors, account: account, identity: identity)
        tableView.reloadData()
    }
}

@available(iOS 14.0, *)
extension GroupNameAppearanceViewController: UIColorPickerViewControllerDelegate {
    func colorPickerViewControllerDidSelectColor(_ viewController: UIColorPickerViewController) { select(viewController.selectedColor) }
}
