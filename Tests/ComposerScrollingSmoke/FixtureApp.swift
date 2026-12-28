import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Tests", sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = FixtureController()
        self.window = window
        window.makeKeyAndVisible()
    }
}
final class FixtureController: UIViewController {
    let composer = ChatViewInputBar()
    let viewport = UIView()
    var viewportWidth: NSLayoutConstraint!
    var viewportHeight: NSLayoutConstraint!
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    var textView: UITextView { composer.inputTextView }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        viewport.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(viewport)
        viewport.addSubview(composer)
        viewportWidth = viewport.widthAnchor.constraint(equalToConstant: 320)
        viewportHeight = viewport.heightAnchor.constraint(equalToConstant: 420)
        NSLayoutConstraint.activate([
            viewport.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            viewport.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            viewportWidth, viewportHeight,
            composer.leadingAnchor.constraint(equalTo: viewport.leadingAnchor),
            composer.trailingAnchor.constraint(equalTo: viewport.trailingAnchor),
            composer.bottomAnchor.constraint(equalTo: viewport.bottomAnchor)
        ])
        composer.installSendButton(UIButton(type: .system))
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { @MainActor in
            do {
                try await checks()
                write("PASS: short/growing/capped composer, long draft editing, typed and pasted text, caret visibility, manual scrolling, narrow/landscape viewport, large font, send-button toggle and clearing", "result.txt")
            } catch { write("FAIL: \(error)", "result.txt") }
        }
    }
    func write(_ value: String, _ name: String) { try? value.write(to: documents.appendingPathComponent(name), atomically: true, encoding: .utf8) }
    func require(_ value: Bool, _ message: String) throws {
        if !value { throw NSError(domain: message, code: 1) }
    }
    func settle() async {
        view.setNeedsLayout(); view.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 180_000_000)
        view.layoutIfNeeded()
    }
    func caretVisible(_ stage: String) throws {
        guard let range = textView.selectedTextRange else { throw NSError(domain: "missing selection", code: 1) }
        let caret = textView.caretRect(for: range.end)
        try require(caret.minY >= textView.bounds.minY - 2 && caret.maxY <= textView.bounds.maxY + 2,
                    "\(stage): caret \(caret) outside viewport \(textView.bounds), content \(textView.contentSize)")
    }
    @MainActor func checks() async throws {
        write("short draft", "progress.txt")
        textView.becomeFirstResponder()
        composer.text = "Hello"
        await settle()
        let shortHeight = textView.bounds.height
        try require(shortHeight >= 56 && shortHeight < 90, "short composer height \(shortHeight)")
        composer.text = "Line one\nLine two\nLine three"
        await settle()
        try require(textView.bounds.height > shortHeight + 10, "composer does not grow for multiline text")
        let long = (1...140).map { "Line \($0): a long message with emoji 👩🏽‍💻 and some words." }.joined(separator: "\n")
        write("long existing draft", "progress.txt")
        composer.text = long
        textView.selectedRange = NSRange(location: (long as NSString).length, length: 0)
        await settle()
        try require(textView.isScrollEnabled && textView.panGestureRecognizer.isEnabled, "long composer cannot be scrolled")
        try require(textView.bounds.height <= 180 && textView.bounds.height < viewport.bounds.height / 2,
                    "long composer consumes chat viewport: \(textView.bounds)")
        try require(textView.contentSize.height > textView.bounds.height * 3, "long text lost or viewport not capped")
        try caretVisible("loaded draft end")
        textView.insertText(" More text at the end")
        await settle(); try caretVisible("edit draft end")
        textView.selectedRange = NSRange(location: (long as NSString).range(of: "Line 70:").location, length: 0)
        await settle(); try caretVisible("move into existing text")
        textView.insertText(" INSERTED IN MIDDLE ")
        await settle(); try caretVisible("edit middle")
        try require(textView.text.contains("INSERTED IN MIDDLE"), "middle edit lost")
        write("manual scrolling", "progress.txt")
        textView.setContentOffset(.zero, animated: false)
        await settle()
        try require(abs(textView.contentOffset.y) < 2, "manual scrolling snapped to caret")
        let bottom = textView.contentSize.height - textView.bounds.height
        textView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        await settle()
        try require(abs(textView.contentOffset.y - bottom) < 2, "cannot scroll to the bottom")
        write("typed text", "progress.txt")
        composer.text = ""
        await settle()
        for number in 1...35 {
            textView.insertText("Typed line \(number)\n")
            await settle()
            try caretVisible("typing line \(number)")
        }
        textView.insertText(long)
        await settle(); try caretVisible("paste")
        write("compact viewport and font", "progress.txt")
        viewportWidth.constant = 280
        viewportHeight.constant = 180
        await settle(); await settle()
        try require(textView.bounds.height <= 73, "landscape composer too tall: \(textView.bounds.height)")
        try caretVisible("compact viewport")
        viewportWidth.constant = 600
        viewportHeight.constant = 420
        textView.font = UIFont.systemFont(ofSize: 32)
        await settle(); await settle()
        try caretVisible("large font and wider viewport")
        Settings.showSendButton = false
        await settle(); try caretVisible("send button hidden")
        Settings.showSendButton = true
        await settle(); try caretVisible("send button shown")
        composer.text = ""
        await settle()
        try require(textView.bounds.height < 95 && !composer.placeholderLabel.isHidden, "clearing leaves tall or nonempty composer")
        try require(abs(textView.contentOffset.y) < 2, "clearing keeps old scroll offset")
        textView.resignFirstResponder()
    }
}
