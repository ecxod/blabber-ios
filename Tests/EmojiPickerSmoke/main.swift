import UIKit

final class EmojiSmokeApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var chosen: [String] = []
    private var executedActions: [String] = []
    private let host = UIViewController()
    private let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        host.view.backgroundColor = .systemBackground
        window.rootViewController = host
        window.makeKeyAndVisible()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.run() }
        return true
    }
    private func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "EmojiSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    private func progress(_ stage: String) {
        try? stage.write(to: documents.appendingPathComponent("progress.txt"), atomically: true, encoding: .utf8)
    }
    private func finish(_ message: String) {
        try? message.write(to: documents.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
    }
    private func capture(_ name: String) {
        guard let window = window else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try? image.pngData()?.write(to: documents.appendingPathComponent(name + ".png"))
    }
    private func run() {
        progress("context and renderer")
        do {
            try check(EmojiCatalog.shared?.groups.count == 9, "The catalog must be in the actual app bundle")
            for emoji in ["👍", "👍🏽", "❤️", "🇩🇪", "👨‍👩‍👧‍👦"] {
                try check(EmojiPickerViewController.canRender(emoji), "A supported emoji was hidden: " + emoji)
            }
            guard #available(iOS 14.0, *) else { throw NSError(domain: "EmojiSmoke", code: 2) }
            let snapshot = UIView(frame: CGRect(x: 0, y: 0, width: 220, height: 72))
            snapshot.backgroundColor = UIColor(red: 0.85, green: 0.96, blue: 0.78, alpha: 1)
            let text = UILabel(frame: snapshot.bounds.insetBy(dx: 12, dy: 8))
            text.text = "Eine Nachricht im Chat"
            text.textColor = .black
            snapshot.addSubview(text)
            let context = MessageReactionContextController(emojis: ["👍", "❤️", "😂", "😮", "😢", "🙏"], sourceRect: CGRect(x: 40, y: 230, width: 220, height: 72), snapshot: snapshot)
            context.messageActions = UIMenu(title: "", children: ["Antworten", "Weiterleiten", "Kopieren", "Lokal löschen"].map { title in
                UIAction(title: title, image: UIImage(systemName: title == "Lokal löschen" ? "trash" : "arrowshape.turn.up.left"), attributes: title == "Lokal löschen" ? [.destructive] : []) { _ in self.executedActions.append(title) }
            })
            context.strip.more.addAction(UIAction { _ in
                context.dismiss(animated: false) { self.showPicker() }
            }, for: .touchUpInside)
            host.present(context, animated: false) {
                do {
                    context.view.layoutIfNeeded()
                    context.strip.layoutIfNeeded()
                    try self.check(context.strip.emojiButtons.count == 6, "Six quick choices must be visible")
                    let menu = context.view.subviews.first { $0.accessibilityIdentifier == "messageActionsBelowBubble" }!
                    let bubble = context.view.subviews.first { $0.accessibilityIdentifier == "messageBubblePreview" }!
                    try self.check(context.strip.frame.maxY <= bubble.frame.minY && bubble.frame.maxY <= menu.frame.minY, "Reactions must appear above and actions below the bubble")
                    try self.check(context.strip.more.image(for: .normal) != nil, "The plus button must be visible")
                    try self.check(context.strip.emojiButtons.allSatisfy { $0.bounds.width >= 44 && $0.bounds.height >= 44 }, "Quick choices need usable touch targets")
                    self.capture("reaction-context")
                    let stack = menu.subviews.compactMap { $0 as? UIStackView }.first!
                    (stack.arrangedSubviews.first as? UIButton)?.sendActions(for: .touchUpInside)
                    try self.check(self.executedActions == ["Antworten"], "The lower menu must invoke the original action exactly once")
                    context.strip.more.sendActions(for: .touchUpInside)
                } catch { self.finish("FAIL: " + error.localizedDescription) }
            }
        } catch { finish("FAIL: " + error.localizedDescription) }
    }
    private func showPicker() {
        progress("presenting picker")
        EmojiPickerViewController.show(from: host, selected: ["👍"]) { value in
            self.chosen.append(value)
            self.showLargeMessage()
        }
        guard let navigation = host.presentedViewController as? UINavigationController,
              let picker = navigation.topViewController as? EmojiPickerViewController else { finish("FAIL: Plus did not open the picker"); return }
        waitForCatalog(picker, attempts: 100)
    }
    private func waitForCatalog(_ picker: EmojiPickerViewController, attempts: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let count = (0..<picker.numberOfSections(in: picker.collectionView)).reduce(0) { $0 + picker.collectionView(picker.collectionView, numberOfItemsInSection: $1) }
            let navigation = picker.navigationController
            let transitioning = navigation?.isBeingPresented == true || navigation?.transitionCoordinator != nil
            if (count == 0 || transitioning) && attempts > 0 { self.waitForCatalog(picker, attempts: attempts - 1); return }
            do {
                try self.check(!transitioning, "Wait until the sheet presentation has completed before selecting")
                try self.check(count > 1000, "The full supported catalog must replace the eight suggestions")
                try self.check(picker.navigationController?.modalPresentationStyle == .pageSheet, "The full picker must be a bottom sheet")
                picker.collectionView.layoutIfNeeded()
                self.capture("emoji-picker")
                self.window?.overrideUserInterfaceStyle = .dark
                picker.view.layoutIfNeeded()
                self.capture("emoji-picker-dark")
                let search = picker.navigationItem.searchController!
                search.searchBar.text = "Herz"
                picker.updateSearchResults(for: search)
                let matches = (0..<picker.numberOfSections(in: picker.collectionView)).reduce(0) { $0 + picker.collectionView(picker.collectionView, numberOfItemsInSection: $1) }
                try self.check(matches > 5 && matches < count, "German search must filter the actual grid")
                search.searchBar.text = "👍"
                picker.updateSearchResults(for: search)
                picker.collectionView.layoutIfNeeded()
                let selected = picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 0))
                try self.check(selected?.accessibilityTraits.contains(.selected) == true, "The existing own reaction must be marked selected")
                search.searchBar.text = "👍🏽"
                picker.updateSearchResults(for: search)
                try self.check(picker.numberOfSections(in: picker.collectionView) == 1 && picker.collectionView(picker.collectionView, numberOfItemsInSection: 0) == 1, "Skin tone variants must be individually selectable")
                self.progress("selecting skin tone after completed presentation")
                picker.collectionView(picker.collectionView, didSelectItemAt: IndexPath(item: 0, section: 0))
            } catch { self.finish("FAIL: " + error.localizedDescription) }
        }
    }
    private func cancelAfterPresentation(attempts: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            guard let navigation = self.host.presentedViewController else { self.finish("FAIL: Cancel picker was not presented"); return }
            if navigation.isBeingPresented || navigation.transitionCoordinator != nil {
                if attempts > 0 { self.cancelAfterPresentation(attempts: attempts - 1) }
                else { self.finish("FAIL: Cancel picker transition did not complete") }
                return
            }
            navigation.dismiss(animated: false) {
                self.finish(self.chosen == ["👍🏽"] ? "PASS: six reactions, plus, lower actions, complete bottom sheet, search, skin tone choice, large emoji and cancellation" : "FAIL: Unexpected callback")
            }
        }
    }

    private func showLargeMessage() {
        progress("selection callback and large emoji")
        do {
            try check(chosen == ["👍🏽"], "A choice must call back exactly once with the complete sequence")
            let bubble = UIView(frame: CGRect(x: 90, y: 200, width: 160, height: 155))
            bubble.backgroundColor = UIColor(red: 0.06, green: 0.30, blue: 0.23, alpha: 1)
            bubble.layer.cornerRadius = 16
            let text = UITextView(frame: CGRect(x: 12, y: 8, width: 136, height: 112))
            text.backgroundColor = .clear
            text.isScrollEnabled = false
            text.textContainerInset = .zero
            text.textContainer.lineFragmentPadding = 1
            text.isEditable = false
            text.attributedText = EmojiMessagePresentation.text(for: "👍🏽")
            try check(((text.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.pointSize ?? 0) >= 80, "A single emoji must be large")
            try check(text.sizeThatFits(CGSize(width: 136, height: 500)).height <= 112, "The large emoji must fit its bubble without clipping")
            for value in ["hello 👍", "👍🏽👍", "1", "©"] { try check(EmojiMessagePresentation.text(for: value) == nil, "Mixed/ordinary text must retain the normal message style") }
            bubble.addSubview(text)
            let metadata = UILabel(frame: CGRect(x: 24, y: 122, width: 124, height: 20))
            metadata.font = .preferredFont(forTextStyle: .caption1)
            metadata.text = "20:00 ✓"
            metadata.textAlignment = .right
            bubble.addSubview(metadata)
            host.view.addSubview(bubble)
            capture("single-emoji")
            // Canceling the full picker must not send an extra reaction.
            EmojiPickerViewController.show(from: host, selected: []) { _ in self.finish("FAIL: Cancel sent a reaction") }
            progress("cancel picker")
            self.cancelAfterPresentation(attempts: 100)
        } catch { finish("FAIL: " + error.localizedDescription) }
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(EmojiSmokeApp.self))
