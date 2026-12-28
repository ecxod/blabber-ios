import UIKit

@UIApplicationMain final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Tests", sessionRole: session.role); config.delegateClass = SceneDelegate.self; return config
    }
}
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene); window.rootViewController = FixtureController(); self.window = window; window.makeKeyAndVisible()
    }
}
final class FixtureController: UIViewController {
    let composer = ChatViewInputBar()
    let previews = QuotedMessagePreviewList()
    let conversation = FixtureConversation()
    var composerWidth: NSLayoutConstraint!
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        view.addSubview(composer); view.addSubview(previews)
        composer.quoteConversation = conversation
        composerWidth = composer.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor)
        NSLayoutConstraint.activate([
            composer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), composerWidth,
            composer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            previews.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16), previews.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            previews.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16)
        ])
        composer.installSendButton(UIButton(type: .system))
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { @MainActor in
            do { try await checks(); write("PASS: selected Unicode text, draft preservation, nested/blank quotes, media references, inline composer round-trip and deletion, image thumbnail, audio waveform, missing/foreign media fallback and stale reuse", "result.txt") }
            catch { write("FAIL: \(error)", "result.txt") }
        }
    }
    func write(_ value: String, _ name: String) { try? value.write(to: documents.appendingPathComponent(name), atomically: true, encoding: .utf8) }
    func require(_ value: Bool, _ message: String) throws { if !value { throw NSError(domain: message, code: 1) } }
    func pause(_ duration: Double = 0.3) async {
        view.setNeedsLayout(); view.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000)); view.layoutIfNeeded()
    }
    func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
    func screenshot(_ name: String) {
        guard let window = view.window else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try? image.pngData()?.write(to: documents.appendingPathComponent(name))
    }
    @MainActor func checks() async throws {
        write("text selection", "progress.txt")
        let original = "👩🏽‍💻 Diesen Anfang nicht zitieren. Nur diesen Abschnitt markieren. Und das Ende auch nicht."
        let range = (original as NSString).range(of: "Nur diesen Abschnitt")
        try require(MessageQuote.selectedText(in: original, range: range) == "Nur diesen Abschnitt", "Unicode selection is not exact")
        try require(MessageQuote.selectedText(in: original, range: NSRange(location: 1, length: 1)) == nil, "split surrogate must not become a quote")
        try require(MessageQuote.selectedText(in: original, range: NSRange(location: NSNotFound, length: 1)) == nil, "invalid range accepted")
        try require(MessageQuote.format("a\n\n>b") == "> a\n> \n>>b", "blank/nested quote lost")
        try require(MessageQuote.displayText("\nordinary text\n") == "\nordinary text\n", "ordinary text changed")
        composer.text = "Meine Antwort:"
        var selected: String?
        let selector = MessageTextSelectionController(message: original) { value in
            selected = value; self.composer.text = MessageQuote.append(value, to: self.composer.text)
        }
        let navigation = UINavigationController(rootViewController: selector)
        present(navigation, animated: false); await pause()
        selector.textView.selectedRange = range
        selector.textViewDidChangeSelection(selector.textView)
        try require(selector.navigationItem.rightBarButtonItem?.isEnabled == true, "quote selection action disabled")
        selector.quote()
        for _ in 0..<40 { if selected != nil { break }; await pause(0.15) }
        try require(selected == "Nur diesen Abschnitt" && composer.text == "Meine Antwort:\n> Nur diesen Abschnitt\n", "selection reply lost draft or quoted the whole message: selection=\(String(describing: selected)), draft=\(String(describing: composer.text))")
        write("media compose", "progress.txt")
        let imageRef = MessageQuote.MediaReference(peer: "bob@example.test", id: "photo/ä;=?", sender: "jid:bob@example.test", kind: "image")
        try require(MessageQuote.MediaReference(uri: imageRef.uri) == imageRef, "reference URL round-trip failed")
        try require(!imageRef.uri.contains("aesgcm") && !imageRef.uri.contains("https:"), "quote contains a media URL")
        let photo = "📷 Ausflug.png\n" + imageRef.uri
        let audioRef = MessageQuote.MediaReference(peer: "bob@example.test", id: "voice-1", sender: "jid:bob@example.test", kind: "audio")
        let audio = "🎵 Nachricht.m4a\n" + audioRef.uri
        let wire = MessageQuote.append(photo, to: "Entwurf 👋") + "Meine Antwort\n" + MessageQuote.format(audio)
        let imageURL = documents.appendingPathComponent("photo.png")
        let fixtureImage = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160)).image { context in
            UIColor.systemBlue.setFill(); context.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
            UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: 60, y: 30, width: 100, height: 100)).fill()
        }
        try fixtureImage.pngData()!.write(to: imageURL)
        var imageAppendix = ChatAttachmentAppendix(); imageAppendix.filename = "Ausflug.png"; imageAppendix.mimetype = "image/png"
        var audioAppendix = ChatAttachmentAppendix(); audioAppendix.filename = "Nachricht.m4a"; audioAppendix.mimetype = "audio/mp4"
        DBChatHistoryStore.instance.rows = [imageRef.id: ConversationEntry(id: 1, payload: .attachment("unused", imageAppendix)), audioRef.id: ConversationEntry(id: 2, payload: .attachment("unused", audioAppendix))]
        let audioURL = documents.appendingPathComponent("Nachricht.m4a")
        try FileManager.default.copyItem(at: Bundle.main.url(forResource: "audio", withExtension: "m4a")!, to: audioURL)
        DownloadStore.instance.files = ["1": imageURL, "2": audioURL]
        composer.text = wire
        await pause()
        try require(composer.text == wire, "inline media changed the wire fallback")
        try require(!composer.inputTextView.text.contains("xmpp:"), "implementation URI visible in composer")
        var attachments = 0
        composer.inputTextView.attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: composer.inputTextView.attributedText.length)) { value, _, _ in
            if value is QuoteTextAttachment { attachments += 1 }
        }
        try require(attachments == 2, "composer does not show both media cards")
        let first = composer.inputTextView.attributedText.attribute(.attachment, at: (composer.inputTextView.text as NSString).range(of: "\u{fffc}").location, effectiveRange: nil) as! QuoteTextAttachment
        let archive = try NSKeyedArchiver.archivedData(withRootObject: first, requiringSecureCoding: true)
        let restored = try NSKeyedUnarchiver.unarchivedObject(ofClass: QuoteTextAttachment.self, from: archive)
        try require(restored?.fallback == first.fallback, "copy/paste archive lost quote metadata")
        let adjacent = NSMutableAttributedString(attachment: first)
        adjacent.append(NSAttributedString(attachment: first))
        try require(MessageQuoteComposer.serialize(adjacent) == first.fallback + "\n" + first.fallback, "adjacent copied quotes were merged")
        let inherited = NSMutableAttributedString(string: "\u{fffc}Typed", attributes: [.attachment: first])
        try require(MessageQuoteComposer.serialize(inherited) == first.fallback + "\nTyped", "typing next to a quote was discarded")
        let display = MessageQuote.displayText(wire)
        try require(display.contains("Entwurf 👋") && display.contains("Meine Antwort") && !display.contains("xmpp:"), "media quote swallowed reply text")
        previews.set(text: wire, conversation: conversation)
        for _ in 0..<80 {
            let wave = descendants(previews).compactMap { $0 as? QuoteWaveformView }.first { !$0.isHidden }
            let hasImage = descendants(previews).compactMap { $0 as? UIImageView }.contains { ($0.image?.size.width ?? 0) >= 200 }
            if wave?.samples.count == 48 && hasImage { break }
            await pause(0.15)
        }
        let images = descendants(previews).compactMap { $0 as? UIImageView }
        screenshot("quoted-media.png")
        try require(images.contains { ($0.image?.size.width ?? 0) >= 200 }, "quoted image thumbnail was not decoded: sizes=\(images.map { $0.image?.size.width ?? 0 })")
        let wave = descendants(previews).compactMap { $0 as? QuoteWaveformView }.first { !$0.isHidden }
        screenshot("quoted-media.png")
        let directAudio = wave?.samples.count == 48 ? nil : AttachmentPreviewLoader.generate(url: audioURL, kind: .audio)
        write("directAudio=\(directAudio?.waveform.count ?? -1), decodedImageWidths=\(images.map { $0.image?.size.width ?? 0 })", "preview-diagnostics.txt")
        try require(wave?.samples.count == 48 && ((wave?.samples.max() ?? 0) - (wave?.samples.min() ?? 0)) > 0.3, "quoted audio has no real waveform: count=\(wave?.samples.count ?? -1), min=\(wave?.samples.min() ?? -1), max=\(wave?.samples.max() ?? -1), direct=\(directAudio?.waveform.count ?? -1)")
        screenshot("quoted-media.png")
        for width in [CGFloat(320), CGFloat(280)] {
            composerWidth.constant = width - view.safeAreaLayoutGuide.layoutFrame.width
            await pause()
            try require(abs(composer.inputTextView.bounds.width - (width - 128)) < 2, "rich quotes reduced the text input width")
            composer.inputTextView.attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: composer.inputTextView.attributedText.length)) { value, _, _ in
                if let attachment = value as? QuoteTextAttachment {
                    assert(attachment.bounds.width <= composer.inputTextView.bounds.width - 25)
                }
            }
            try require(composer.text == wire, "narrow viewport changed the quoted draft")
        }
        screenshot("quoted-media-narrow.png")
        composerWidth.constant = 0
        await pause()
        write("edit, missing file and reuse", "progress.txt")
        let mutable = NSMutableAttributedString(attributedString: composer.inputTextView.attributedText)
        var deletion: NSRange?
        mutable.enumerateAttribute(.attachment, in: NSRange(location: 0, length: mutable.length)) { value, range, stop in
            if value is QuoteTextAttachment { deletion = range; stop.pointee = true }
        }
        mutable.deleteCharacters(in: deletion!)
        composer.inputTextView.attributedText = mutable
        try require(!composer.text!.contains(imageRef.uri) && composer.text!.contains(audioRef.uri), "deleting a media card leaves a hidden reference")
        let missing = MessageQuote.MediaReference(peer: "bob@example.test", id: "missing", sender: "jid:bob@example.test", kind: "image")
        previews.set(text: MessageQuote.format("📷 Missing.png\n" + missing.uri), conversation: conversation)
        await pause()
        try require(previews.arrangedSubviews.count == 1, "missing media lacks a fallback")
        previews.set(text: wire, conversation: FixtureConversation(jid: "carol@example.test"))
        await pause(0.5)
        try require(!descendants(previews).compactMap { $0 as? UIImageView }.contains { ($0.image?.size.width ?? 0) >= 200 }, "quote displayed another chat's thumbnail")
        previews.set(text: wire, conversation: conversation)
        previews.set(text: "ordinary message", conversation: conversation)
        await pause(0.5)
        try require(previews.isHidden && previews.arrangedSubviews.isEmpty, "stale preview repopulated a reused row")
        composer.text = ""
        await pause()
        try require(composer.text == "" && composer.inputTextView.bounds.height < 95, "clearing a rich quote did not reset the composer")
    }
}
