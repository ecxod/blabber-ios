import UIKit
import Foundation
import Darwin

// Only the app's database/file lookup is replaced. The player view, waveform,
// media decoder, icon style and gesture interaction are the production sources.
struct ConversationEntry { let id: Int }
struct ChatAttachmentAppendix {
    var filename: String? = "audio.m4a";
    var filesize: Int? = nil;
    var mimetype: String? = "audio/mp4";
}
final class DownloadStore {
    static let instance = DownloadStore();
    func url(for id: String) -> URL? { Bundle.main.url(forResource: "audio", withExtension: "m4a") }
}

final class SmokeCell: UITableViewCell {
    let attachment = AttachmentContentView(frame: .zero);
    var interaction: AttachmentTapInteraction!;
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier);
        contentView.addSubview(attachment);
        NSLayoutConstraint.activate([
            attachment.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            attachment.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            attachment.topAnchor.constraint(equalTo: contentView.topAnchor),
            attachment.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ]);
        interaction = AttachmentTapInteraction(on: attachment, target: self, action: #selector(openPreview));
    }
    required init?(coder: NSCoder) { return nil }
    @objc private func openPreview() { SmokeApp.finish("FAIL: Audio button opened document preview") }
}
final class SmokeController: UITableViewController {
    let cells = [SmokeCell(style: .default, reuseIdentifier: nil), SmokeCell(style: .default, reuseIdentifier: nil)];
    override func viewDidLoad() {
        super.viewDidLoad();
        tableView.rowHeight = 130;
        for (index, cell) in cells.enumerated() {
            cell.attachment.set(item: ConversationEntry(id: index + 1), url: "https://xmpp.de/synthetic-audio", appendix: ChatAttachmentAppendix());
        };
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { cells.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { cells[indexPath.row] }
}

final class SmokeApp: NSObject, UIApplicationDelegate {
    var window: UIWindow?;
    let controller = SmokeController();
    static func progress(_ stage: String) {
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("progress.txt");
        try? stage.write(to: file, atomically: true, encoding: .utf8);
        print("Native checks: " + stage);
        fflush(stdout);
    }
    static func finish(_ message: String) {
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("result.txt");
        try? message.write(to: file, atomically: true, encoding: .utf8);
        print(message);
        // Let SpringBoard acknowledge the launch before a very early failure
        // exits. The driver also reads result.txt after any rejected launch.
        Thread.sleep(forTimeInterval: 1.5);
        exit(message.hasPrefix("PASS") ? 0 : 1);
    }
    static func check(_ condition: Bool, _ message: String) {
        if !condition { finish("FAIL: " + message) };
    }
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds);
        window.rootViewController = controller;
        self.window = window;
        window.makeKeyAndVisible();
        // Let UIKit finish launch before running the exhaustive regression
        // checks. A cold simulator still needs its main run loop to settle.
        DispatchQueue.main.async { self.runChecks() }
        return true;
    }
    private func runChecks() {
        Self.progress("keyboard contexts and UIKit layout")
        let keyboard = ConversationKeyboardTextView()
        keyboard.setConversation(account: "one@example.test", peer: "friend@example.test")
        let firstContext = keyboard.textInputContextIdentifier
        keyboard.setConversation(account: "one@example.test", peer: "other@example.test")
        Self.check(keyboard.textInputContextIdentifier != firstContext, "Different chats need separate keyboard contexts")
        keyboard.setConversation(account: "two@example.test", peer: "friend@example.test")
        Self.check(keyboard.textInputContextIdentifier != firstContext, "Keyboard contexts must isolate accounts")
        keyboard.setConversation(account: "one@example.test", peer: "friend@example.test")
        let recreated = ConversationKeyboardTextView()
        recreated.setConversation(account: "one@example.test", peer: "friend@example.test")
        Self.check(keyboard.textInputContextIdentifier == firstContext && recreated.textInputContextIdentifier == firstContext, "Reopened chats must restore the same keyboard context")
        Self.check(!(firstContext?.contains("example.test") ?? true), "Keyboard context must not expose JIDs")
        for theme in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: theme)
            for person in 0..<512 {
                let colors = GroupNameAppearance.colors(account: "synthetic@example.test", identity: "synthetic-\(person)", traits: traits)
                Self.check(GroupNameAppearance.contrast(colors.foreground, colors.background) >= 4.5, "Every automatic name color must remain readable in both themes")
            }
        }
        let poor = GroupNameAppearance.Colors(foreground: .red, background: .systemPink)
        let fingerprintCell = OMEMOIdentityTableViewCell(style: .default, reuseIdentifier: nil)
        fingerprintCell.deviceLabel?.text = "Device: 2147483647"
        fingerprintCell.identityLabel.text = Array(repeating: "01234567", count: 8).joined(separator: " ")
        let fitting = fingerprintCell.contentView.systemLayoutSizeFitting(CGSize(width: 320, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        fingerprintCell.frame = CGRect(x: 0, y: 0, width: 320, height: max(120, fitting.height))
        fingerprintCell.layoutIfNeeded()
        let switchFrame = fingerprintCell.trustSwitch.convert(fingerprintCell.trustSwitch.bounds, to: fingerprintCell.contentView)
        Self.check(switchFrame.width >= 40 && switchFrame.height >= 30 && switchFrame.minX >= 0 && switchFrame.maxX <= 320, "Contact OMEMO trust switch must retain its native size within a small iPhone width")
        Self.check(fingerprintCell.identityLabel.numberOfLines == 0 && !fingerprintCell.identityLabel.adjustsFontSizeToFitWidth, "Contact fingerprints must wrap using one regular font")
        for preserve in [true, false] {
            let corrected = GroupNameAppearance.readable(poor, preserveForeground: preserve)
            Self.check(GroupNameAppearance.contrast(corrected.foreground, corrected.background) >= 4.5, "Manual red/pink choices must receive a readable contrast correction")
        }
        let strip = MessageReactionStrip(emojis: ["👍", "❤️", "😂", "🎉", "😮", "😢", "🙏", "👎"])
        strip.frame = CGRect(x: 0, y: 0, width: 296, height: 64)
        strip.layoutIfNeeded()
        for button in strip.emojiButtons { Self.check(button.bounds.width >= 44 && button.bounds.height >= 44, "Reaction emoji must retain a finger-sized target on small screens") }
        Self.check(strip.more.bounds.width >= 44 && strip.more.bounds.height >= 44, "More reaction options must remain tappable")
        var selectedEmoji: String?
        strip.onEmoji = { selectedEmoji = $0 }
        strip.emojiButtons[0].sendActions(for: .touchUpInside)
        Self.check(selectedEmoji == "👍", "Horizontal emoji buttons must dispatch the selected emoji")
        strip.update(selected: ["👍"])
        Self.check(strip.emojiButtons[0].accessibilityTraits.contains(.selected), "Selected reaction must be announced to VoiceOver")
        let badge = MessageReactionBadge()
        badge.setSummary("👍 2", mine: true)
        Self.check(badge.intrinsicContentSize.height >= 44 && badge.intrinsicContentSize.width < 120, "Reaction badge must be compact with a generous touch target")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                Self.progress("message search")
                try MessageSearchChecks.run()
                Self.progress("WebRTC ICE configuration")
                try ICEPeerConnectionChecks.run()
                Self.progress("call audio configuration")
                try DispatchQueue.main.sync { try CallAudioChecks.run() }
                Self.progress("roster lifecycle")
                RosterLifecycleChecks.run()
                Self.progress("public key collections")
                try ChatKeyImportChecks.run()
                Self.progress("message bubble grouping")
                try BubbleGroupingChecks.run()
                Self.progress("sketch rendering")
                try DispatchQueue.main.sync { try SketchChecks.run() }
                Self.progress("legacy OpenPGP payloads")
                try LegacyOpenPGPChecks.run()
                Self.progress("native OpenPGP and Keychain")
                try OpenPGPChecks.run();
                Self.progress("native OTR identity and Keychain")
                try OTRKeychainChecks.run()
                DispatchQueue.main.async {
                    Self.progress("composer layout and input")
                    ComposerInputChecks.run { result in
                        switch result {
                        case .success:
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.exercisePlayer() }
                        case .failure(let error):
                            Self.finish("FAIL: Composer check: " + error.localizedDescription)
                        }
                    }
                };
            } catch { Self.finish("FAIL: Native OpenPGP check: " + error.localizedDescription) };
        };
    }
    private func findButton(in view: UIView) -> UIButton? {
        if let button = view as? UIButton, button.accessibilityIdentifier == "attachmentAudioPlayPause" { return button };
        for child in view.subviews { if let button = findButton(in: child) { return button } };
        return nil;
    }
    private func exercisePlayer() {
        Self.progress("attachment audio playback")
        let first = controller.cells[0];
        let second = controller.cells[1];
        guard let play1 = findButton(in: first), let play2 = findButton(in: second) else { Self.finish("FAIL: Missing production play controls"); return };
        Self.check((first.interaction.recognizer.delegate as AnyObject?) === first.interaction, "Attachment must use its own delegate");
        Self.check((first.interaction.recognizer.delegate as AnyObject?) !== first, "Table cell must not be the attachment delegate");
        let selector = NSSelectorFromString("gestureRecognizer:shouldReceiveTouch:");
        Self.check(first.interaction.responds(to: selector), "Dedicated callback must exist at runtime");
        Self.check(!AttachmentTapInteraction.acceptsTouch(on: play1), "Play control must retain its touch");
        Self.check(!AttachmentTapInteraction.acceptsTouch(on: play1.imageView), "Play icon's nested view must retain its touch");
        Self.check(AttachmentTapInteraction.acceptsTouch(on: first.attachment), "Media preview must still accept ordinary taps");
        play1.sendActions(for: .touchUpInside);
        Self.check(play1.accessibilityLabel == "Pause", "Native audio playback did not start");
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            play1.sendActions(for: .touchUpInside);
            Self.check(play1.accessibilityLabel == "Listen", "Pause did not update the control");
            play1.sendActions(for: .touchUpInside);
            Self.check(play1.accessibilityLabel == "Pause", "Resume failed");
            play2.sendActions(for: .touchUpInside);
            Self.check(play2.accessibilityLabel == "Pause", "Second attachment did not start");
            Self.check(play1.accessibilityLabel == "Listen", "Starting another attachment must pause the first");
            second.attachment.prepareForReuse();
            Self.finish("PASS: Native OpenPGP Swift/C/Go encryption, tamper rejection, isolated Keychain, historic keys, backup restore, confirmed deletion and public-only imports; UIKit delegate exists independently of UITableViewCell; controls retain touches; production AAC player starts, pauses, resumes and coordinates cell reuse");
        };
    }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(SmokeApp.self));

enum MessageQuoteComposer {
    static func serialize(_ text: NSAttributedString) -> String { text.string }
    static func attributedText(_ text: String, in input: UITextView, conversation: ConversationKey?) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: input.font ?? UIFont.preferredFont(forTextStyle: .body)])
    }
}

protocol ConversationKey { }

final class QuoteTextAttachment: NSTextAttachment {
    func updateAppearance(_ traits: UITraitCollection) { }
    func bind(to conversation: ConversationKey?) { }
}
