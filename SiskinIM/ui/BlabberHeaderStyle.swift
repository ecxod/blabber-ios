import UIKit

/// Let UIKit allocate the full space between Back/sidebar and the chat menu.
/// The title itself never reserves an avatar column or caps its width at 60%.
class BaseConversationTitleView: UIView {
    @IBOutlet var nameView: UILabel!
    @IBOutlet var statusView: UILabel!

    override var intrinsicContentSize: CGSize { UIView.layoutFittingExpandedSize }

    override func awakeFromNib() {
        super.awakeFromNib()
        accessibilityIdentifier = "conversation-heading"
        nameView.accessibilityIdentifier = "conversation-peer-name"
        nameView.textAlignment = .natural
        statusView.textAlignment = .natural
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
}

/// Shared styling for list, settings and conversation headers, including search.
enum BlabberHeaderStyle {
    static let inputBorder = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.79, green: 0.59, blue: 0.29, alpha: 1)
            : UIColor(red: 0.52, green: 0.34, blue: 0.13, alpha: 1)
    }
    static let background = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0.58, green: 0.29, blue: 0.08, alpha: 1)
        }
        return UIColor(red: 1.0, green: 0.59, blue: 0.22, alpha: 1)
    }
    static let foreground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .white : UIColor(red: 0.14, green: 0.15, blue: 0.16, alpha: 1)
    }
    static let selectedFieldBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.10) : UIColor.white.withAlphaComponent(0.94)
    }
    static let fieldBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.20) : UIColor.white.withAlphaComponent(0.94)
    }

    static func apply(to navigationBar: UINavigationBar?) {
        guard let navigationBar = navigationBar else { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = background
        appearance.titleTextAttributes = [.foregroundColor: foreground]
        appearance.largeTitleTextAttributes = [.foregroundColor: foreground]
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        if #available(iOS 15.0, *) {
            navigationBar.compactScrollEdgeAppearance = appearance
        }
        navigationBar.barTintColor = background
        navigationBar.tintColor = foreground
    }

    static func apply(to searchBar: UISearchBar) {
        searchBar.barStyle = searchBar.traitCollection.userInterfaceStyle == .dark ? .black : .default
        searchBar.isTranslucent = false
        searchBar.barTintColor = background
        searchBar.backgroundColor = background
        searchBar.tintColor = foreground
        searchBar.searchTextField.textColor = foreground
        searchBar.searchTextField.backgroundColor = fieldBackground
        searchBar.searchTextField.leftView?.tintColor = foreground
        searchBar.searchTextField.attributedPlaceholder = NSAttributedString(
            string: searchBar.placeholder ?? NSLocalizedString("Search", comment: "search field placeholder"),
            attributes: [.foregroundColor: foreground.withAlphaComponent(0.7)])
        searchBar.setScopeBarButtonTitleTextAttributes([.foregroundColor: foreground], for: .normal)
        searchBar.setScopeBarButtonTitleTextAttributes([.foregroundColor: foreground], for: .selected)
        let selected = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            selectedFieldBackground.resolvedColor(with: searchBar.traitCollection).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        searchBar.setScopeBarButtonBackgroundImage(selected, for: .selected)
    }

    static func apply(toTitleView view: UIView?) {
        guard let view = view else { return }
        view.tintColor = foreground
        if let label = view as? UILabel {
            label.textColor = foreground
        }
        for subview in view.subviews {
            apply(toTitleView: subview)
        }
    }
}
