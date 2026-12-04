import UIKit

/// Shared styling for list, settings and conversation headers, including search.
enum BlabberHeaderStyle {
    static let background = UIColor(red: 1.0, green: 0.59, blue: 0.22, alpha: 1.0)
    static let foreground = UIColor(red: 0.14, green: 0.15, blue: 0.16, alpha: 1.0)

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
        searchBar.barStyle = .default
        searchBar.isTranslucent = false
        searchBar.barTintColor = background
        searchBar.backgroundColor = background
        searchBar.tintColor = foreground
        searchBar.searchTextField.textColor = foreground
        searchBar.searchTextField.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        searchBar.searchTextField.leftView?.tintColor = foreground
        searchBar.searchTextField.attributedPlaceholder = NSAttributedString(
            string: searchBar.placeholder ?? NSLocalizedString("Search", comment: "search field placeholder"),
            attributes: [.foregroundColor: foreground.withAlphaComponent(0.7)])
        searchBar.setScopeBarButtonTitleTextAttributes([.foregroundColor: foreground], for: .normal)
        searchBar.setScopeBarButtonTitleTextAttributes([.foregroundColor: foreground], for: .selected)
        let selected = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            UIColor.white.setFill()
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
