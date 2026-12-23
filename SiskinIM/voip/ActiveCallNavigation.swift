import UIKit

/// Owns the call screen, never the media session. Hiding it only changes navigation.
final class ActiveCallNavigation: NSObject {
    private struct Session {
        let id: UUID
        let title: String
        let screen: UIViewController
        var minimized = false
    }
    private var session: Session?
    private var displayedScreen: UIViewController?
    private var transitioning = false
    private var endCompletions: [ObjectIdentifier: () -> Void] = [:]
    private let root: () -> UIViewController?
    private let canPresent: () -> Bool
    private weak var bannerRoot: UIViewController?
    private var banner: UIButton?
    private var reservedBannerHeight: CGFloat = 0

    init(root: @escaping () -> UIViewController? = {
        UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.rootViewController
    }, canPresent: @escaping () -> Bool = {
        UIApplication.shared.applicationState == .active && UIApplication.shared.isProtectedDataAvailable
    }) {
        self.root = root
        self.canPresent = canPresent
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged), name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    @objc private func textSizeChanged() { render() }

    var activeID: UUID? { session?.id }
    var isMinimized: Bool { session?.minimized ?? false }

    @discardableResult
    func show(id: UUID, title: String, automatically: Bool = true,
              makeScreen: () -> UIViewController) -> Bool {
        assert(Thread.isMainThread)
        if session == nil {
            guard canPresent() else { return false }
            session = Session(id: id, title: title, screen: makeScreen())
        }
        guard session?.id == id else { return false }
        if !automatically { session?.minimized = false }
        render()
        return true
    }

    func minimize(id: UUID) {
        assert(Thread.isMainThread)
        guard session?.id == id else { return }
        session?.minimized = true
        render()
    }

    @objc func resume() {
        assert(Thread.isMainThread)
        session?.minimized = false
        render()
    }

    func end(id: UUID, completion: (() -> Void)? = nil) {
        assert(Thread.isMainThread)
        guard let current = session, current.id == id else { return }
        session = nil
        if let completion = completion {
            if displayedScreen === current.screen {
                endCompletions[ObjectIdentifier(current.screen)] = completion
            } else {
                completion()
            }
        }
        render()
    }

    private func render() {
        updateBanner(visible: session?.minimized == true && displayedScreen == nil)
        guard !transitioning else { return }
        if let screen = displayedScreen {
            if session?.screen !== screen || session?.minimized == true {
                transitioning = true
                screen.dismiss(animated: true) { [weak self] in
                    guard let self = self else { return }
                    self.displayedScreen = nil
                    self.transitioning = false
                    self.endCompletions.removeValue(forKey: ObjectIdentifier(screen))?()
                    self.render()
                }
            }
            return
        }
        guard let current = session, !current.minimized, canPresent(), var host = root() else { return }
        while let presented = host.presentedViewController { host = presented }
        // Do not race an attachment sheet, alert or another UIKit transition.
        guard !host.isBeingPresented, !host.isBeingDismissed, !(host is UIAlertController) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.render() }
            return
        }
        current.screen.modalPresentationStyle = .fullScreen
        current.screen.isModalInPresentation = true
        displayedScreen = current.screen
        transitioning = true
        host.present(current.screen, animated: true) { [weak self] in
            self?.transitioning = false
            self?.render()
        }
    }

    private func updateBanner(visible: Bool) {
        guard visible, let current = session, let host = root() else {
            removeBanner()
            return
        }
        let bannerHeight = max(48, UIFont.preferredFont(forTextStyle: .subheadline).lineHeight + 16)
        if bannerRoot !== host || reservedBannerHeight != bannerHeight {
            removeBanner()
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = "active-call-return"
            button.backgroundColor = UIColor(red: 0.06, green: 0.39, blue: 0.21, alpha: 1)
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.contentEdgeInsets = UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
            button.addTarget(self, action: #selector(resume), for: .touchUpInside)
            button.translatesAutoresizingMaskIntoConstraints = false
            reservedBannerHeight = bannerHeight
            host.additionalSafeAreaInsets.top += bannerHeight
            host.view.addSubview(button)
            NSLayoutConstraint.activate([
                button.topAnchor.constraint(equalTo: host.view.safeAreaLayoutGuide.topAnchor, constant: -bannerHeight),
                button.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
                button.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
                button.heightAnchor.constraint(equalToConstant: bannerHeight)
            ])
            banner = button
            bannerRoot = host
        }
        let text = String(format: NSLocalizedString("Return to call · %@", comment: "ongoing call banner"), current.title)
        banner?.setTitle(text, for: .normal)
        banner?.accessibilityLabel = text
        if let button = banner { host.view.bringSubviewToFront(button) }
    }

    private func removeBanner() {
        if banner != nil, let host = bannerRoot {
            host.additionalSafeAreaInsets.top = max(0, host.additionalSafeAreaInsets.top - reservedBannerHeight)
        }
        banner?.removeFromSuperview()
        banner = nil
        bannerRoot = nil
        reservedBannerHeight = 0
    }
}
