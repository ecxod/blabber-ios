import UIKit

/// One app window; forwards scene events to the existing XMPP/call lifecycle.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var app: AppDelegate? { UIApplication.shared.delegate as? AppDelegate }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        if window == nil {
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()
            self.window = window
        }
        app?.window = window
        app?.configureInitialRootView()
        switch Settings.appearance {
        case .light: window?.overrideUserInterfaceStyle = .light
        case .dark: window?.overrideUserInterfaceStyle = .dark
        default: window?.overrideUserInterfaceStyle = .unspecified
        }
        window?.makeKeyAndVisible()
        DispatchQueue.main.async { [weak self] in
            self?.open(options.urlContexts)
            for activity in options.userActivities { self?.continueActivity(activity) }
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        app?.applicationDidBecomeActive(UIApplication.shared)
        CallManager.instance?.refreshActiveCallPresentation()
    }
    func sceneWillResignActive(_ scene: UIScene) { app?.applicationWillResignActive(UIApplication.shared) }
    func sceneWillEnterForeground(_ scene: UIScene) { app?.applicationWillEnterForeground(UIApplication.shared) }
    func sceneDidEnterBackground(_ scene: UIScene) { app?.applicationDidEnterBackground(UIApplication.shared) }
    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) { open(contexts) }
    func scene(_ scene: UIScene, continue activity: NSUserActivity) { continueActivity(activity) }

    private func open(_ contexts: Set<UIOpenURLContext>) {
        for context in contexts {
            var options: [UIApplication.OpenURLOptionsKey: Any] = [.openInPlace: context.options.openInPlace]
            if let source = context.options.sourceApplication { options[.sourceApplication] = source }
            if let annotation = context.options.annotation { options[.annotation] = annotation }
            _ = app?.application(UIApplication.shared, open: context.url, options: options)
        }
    }
    private func continueActivity(_ activity: NSUserActivity) {
        _ = app?.application(UIApplication.shared, continue: activity, restorationHandler: { _ in })
    }
}
