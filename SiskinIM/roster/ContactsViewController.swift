import UIKit
import Combine

/// Keep the existing roster and bookmarks controllers, including storyboard
/// actions and room search, under one contact navigation stack.
final class ContactsViewController: UIViewController {
    private let roster: RosterViewController
    private let bookmarks: BookmarksController
    private let scope = UISegmentedControl(items: [NSLocalizedString("All", comment: "contacts scope"), NSLocalizedString("Available", comment: "contacts scope"), NSLocalizedString("Bookmarks", comment: "contacts scope")])
    private var visible: UIViewController?
    private var subscriptions = Set<AnyCancellable>()

    init(roster: RosterViewController, bookmarks: BookmarksController) {
        self.roster = roster; self.bookmarks = bookmarks
        super.init(nibName: nil, bundle: nil)
        title = NSLocalizedString("Contacts", comment: "contacts tab")
    }
    required init?(coder: NSCoder) { fatalError("Use init(roster:bookmarks:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "contacts-and-bookmarks"
        definesPresentationContext = true
        scope.accessibilityIdentifier = "contacts-all-available-bookmarks"
        scope.apportionsSegmentWidthsByContent = true
        scope.selectedSegmentIndex = Settings.rosterAvailableOnly ? 1 : 0
        scope.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
        navigationItem.titleView = scope
        Settings.$rosterAvailableOnly.receive(on: DispatchQueue.main).sink { [weak self] value in
            guard let self = self, self.scope.selectedSegmentIndex != 2 else { return }
            self.scope.selectedSegmentIndex = value ? 1 : 0
        }.store(in: &subscriptions)
        show(roster)
        updateColors()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateColors()
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded { updateColors() }
    }
    private func updateColors() {
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        scope.backgroundColor = UIColor.black.withAlphaComponent(0.08)
        scope.selectedSegmentTintColor = BlabberHeaderStyle.selectedFieldBackground
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: BlabberHeaderStyle.foreground, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)]
        scope.setTitleTextAttributes(attributes, for: .normal)
        scope.setTitleTextAttributes(attributes, for: .selected)
    }
    @objc private func scopeChanged() {
        if scope.selectedSegmentIndex == 2 { show(bookmarks) }
        else {
            Settings.rosterAvailableOnly = scope.selectedSegmentIndex == 1
            show(roster)
        }
    }
    private func show(_ child: UIViewController) {
        guard visible !== child else { return }
        navigationItem.searchController?.isActive = false
        navigationItem.searchController = nil
        let previous = visible
        previous?.willMove(toParent: nil)
        addChild(child)
        child.loadViewIfNeeded()
        child.definesPresentationContext = false
        child.view.frame = view.bounds
        func finishTransition() {
            previous?.removeFromParent()
            child.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                child.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
                child.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
                child.view.topAnchor.constraint(equalTo: self.view.topAnchor),
                child.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)
            ])
            child.didMove(toParent: self)
        }
        if let previous = previous {
            transition(from: previous, to: child, duration: 0, options: [], animations: nil) { _ in finishTransition() }
        } else {
            view.addSubview(child.view)
            finishTransition()
        }
        visible = child
        navigationItem.leftBarButtonItems = child.navigationItem.leftBarButtonItems
        navigationItem.rightBarButtonItems = child.navigationItem.rightBarButtonItems
        navigationItem.searchController = child.navigationItem.searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }
}
