import UIKit
import AVFoundation
import PhotosUI

final class FixtureCallScreen: UIViewController {
    var savedMute = false
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .darkGray
        let label = UILabel(); label.text = "Active call fixture"; label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: view.centerXAnchor), label.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
    }
}

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, PHPickerViewControllerDelegate {
    var window: UIWindow?
    var navigation: ActiveCallNavigation!
    var player: AVAudioPlayer!
    var root: UIViewController!
    var chats: UINavigationController!
    var foreground = true
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        progress("app launch")
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Tests", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func progress(_ text: String) {
        try? text.write(to: documents.appendingPathComponent("progress.txt"), atomically: true, encoding: .utf8)
    }
    func start(window: UIWindow) {
        progress("scene connected")
        let chat = UIViewController(); chat.view.backgroundColor = .systemBackground; chat.title = "Chats"
        chats = UINavigationController(rootViewController: chat)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let split = UISplitViewController(style: .doubleColumn)
            split.setViewController(chats, for: .primary)
            split.setViewController(UINavigationController(rootViewController: UIViewController()), for: .secondary)
            root = split
        } else { root = chats }
        root.additionalSafeAreaInsets.top = 7
        self.window = window; window.rootViewController = root; window.makeKeyAndVisible()
        navigation = ActiveCallNavigation(root: { [unowned self] in self.root }, canPresent: { [unowned self] in self.foreground })
        DispatchQueue.main.asyncAfter(deadline: .now()+0.5) {
            Task { @MainActor in
                do { try await self.checks(); self.result("PASS: retained call screen, ongoing audio, chats, foreground, banner, fast resume, stale end, replacement call and attachment sheet") }
                catch { self.result("FAIL: \(error)") }
            }
        }
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) { }
    func result(_ text: String) { try? text.write(to: documents.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8) }
    func require(_ value: Bool, _ message: String) throws { if !value { throw NSError(domain: message, code: 1) } }
    func pause(_ seconds: Double = 0.7) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    func banner() -> UIView? { root.view.subviews.first { $0.accessibilityIdentifier == "active-call-return" } }
    @MainActor func checks() async throws {
        progress("checks started")
        let baseline = root.additionalSafeAreaInsets.top
        player = try AVAudioPlayer(contentsOf: Bundle.main.url(forResource: "audio", withExtension: "m4a")!)
        player.numberOfLoops = -1; player.volume = 0; try require(player.play(), "fixture audio did not start")
        let first = UUID(); let screen = FixtureCallScreen(); var factories = 0
        navigation.show(id: first, title: "Test contact") { factories += 1; return screen }
        await pause(); try require(root.presentedViewController === screen, "initial call screen")
        screen.savedMute = true
        let startTime = player.currentTime
        progress("minimize")
        navigation.minimize(id: first); await pause()
        try require(root.presentedViewController == nil && banner() != nil, "minimize reveals chats and return banner")
        try require(root.additionalSafeAreaInsets.top > baseline, "banner reserves navigation space")
        try require(player.isPlaying && player.currentTime != startTime, "audio stopped while minimizing")
        let otherChat = UIViewController(); otherChat.title = "Another chat"; otherChat.view.backgroundColor = .systemBackground
        let composer = UITextView(frame: CGRect(x: 12, y: 120, width: 220, height: 100)); otherChat.view.addSubview(composer)
        chats.pushViewController(otherChat, animated: false); composer.text = "A message in another chat"
        foreground = false; foreground = true
        navigation.show(id: first, title: "Test contact") { factories += 1; return FixtureCallScreen() }
        await pause(0.2)
        try require(root.presentedViewController == nil && navigation.isMinimized && factories == 1, "foreground must preserve intentional minimization")
        screenshot("chat-with-call.png")
        (banner() as? UIButton)?.sendActions(for: .touchUpInside)
        navigation.resume(); await pause()
        try require(root.presentedViewController === screen && screen.savedMute && factories == 1, "resume reuses screen and state")
        try require(banner() == nil && root.additionalSafeAreaInsets.top == baseline, "return removes banner inset")
        progress("rapid resume")
        navigation.minimize(id: first); navigation.resume(); await pause(1.3)
        try require(root.presentedViewController === screen, "rapid resume during dismissal")
        progress("replacement")
        var ended = 0
        navigation.minimize(id: first)
        navigation.end(id: first) { ended += 1 }
        let second = UUID(); let replacement = FixtureCallScreen()
        navigation.show(id: second, title: "Second contact") { return replacement }
        await pause(1.4)
        try require(root.presentedViewController === replacement && ended == 1, "end while dismissing must not close replacement")
        navigation.end(id: first)
        try require(navigation.activeID == second, "stale end must not clear current call")
        navigation.minimize(id: second); await pause()
        progress("attachment")
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .any(of: [.videos, .images])
        config.preferredAssetRepresentationMode = .current
        let attachment = PHPickerViewController(configuration: config)
        attachment.delegate = self
        root.present(attachment, animated: true)
        // PhotosUI prepares an out-of-process view service on a cold Simulator.
        for _ in 0..<100 {
            if root.presentedViewController === attachment { break }
            await pause(0.15)
        }
        await pause(0.5)
        screenshot("photo-picker-before-end.png")
        try require(root.presentedViewController === attachment, "photo picker not presented before ending call: " + String(describing: root.presentedViewController))
        navigation.end(id: second); await pause(0.2)
        screenshot("photo-picker-after-end.png")
        try require(root.presentedViewController === attachment, "hidden call ending closed photo picker: " + String(describing: root.presentedViewController))
        try require(banner() == nil && root.additionalSafeAreaInsets.top == baseline, "ended call must clear banner and restore insets")
        try require(composer.text == "A message in another chat" && player.isPlaying, "navigation lost chat text or stopped audio")
        attachment.dismiss(animated: false); player.stop()
    }
    func screenshot(_ name: String) {
        let image = UIGraphicsImageRenderer(bounds: window!.bounds).image { context in window!.drawHierarchy(in: window!.bounds, afterScreenUpdates: true) }
        try? image.pngData()?.write(to: documents.appendingPathComponent(name))
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let app = UIApplication.shared.delegate as? AppDelegate else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        app.start(window: window)
    }
}
