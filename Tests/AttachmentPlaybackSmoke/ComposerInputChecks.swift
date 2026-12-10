import UIKit
import Combine

// Only persistence, Markdown painting and the unexercised audio recorder are
// replaced. Layout, settings subscription and Return handling are production code.
final class ComposerSettingsFixture {
    @Published var showSendButton = true
    var enableMarkdownFormatting = false
}
let Settings = ComposerSettingsFixture()

enum Markdown {
    static func font(withTextStyle style: UIFont.TextStyle, andTraits traits: UIFontDescriptor.SymbolicTraits) -> UIFont { .preferredFont(forTextStyle: style) }
    static func applyStyling(attributedString: NSMutableAttributedString, defTextStyle: UIFont.TextStyle, showEmoticons: Bool) {}
}

enum MessageTextView {
    final class CustomLayoutManager: NSLayoutManager {}
}

final class VoiceRecordingView: UIView {
    func startRecording() { preconditionFailure("Composer checks must not access the microphone") }
}

enum ComposerInputChecks {
    private final class Delegate: ChatViewInputBarDelegate {
        var sends = 0
        func sendMessage() { sends += 1 }
        func messageTextCleared() {}
    }
    private final class Position: UITextPosition {}
    private final class MarkedRange: UITextRange {
        override var start: UITextPosition { Position() }
        override var end: UITextPosition { Position() }
        override var isEmpty: Bool { false }
    }
    private final class ComposingTextView: UITextView {
        override var markedTextRange: UITextRange? { MarkedRange() }
    }

    static func run(completion: @escaping (Result<Void, Error>) -> Void) {
        precondition(Thread.isMainThread)
        let previous = Settings.showSendButton
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 140))
        let finish: (Result<Void, Error>) -> Void = { result in
            host.removeFromSuperview()
            Settings.showSendButton = previous
            completion(result)
        }
        func check(_ condition: Bool, _ message: String) throws {
            if !condition { throw NSError(domain: "ComposerInputChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        // Ask for geometry before UIKit has created either lazy subview.
        // The layout callbacks must not recursively request titleLabel.
        let freshButton = ComposerEncryptionButton(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        let imageRect = freshButton.imageRect(forContentRect: freshButton.bounds)
        let titleRect = freshButton.titleRect(forContentRect: freshButton.bounds)
        do {
            try check(freshButton.bounds.contains(imageRect) && freshButton.bounds.contains(titleRect), "Fresh encryption-button geometry must fit without initializing titleLabel")
            try check(titleRect.minY >= imageRect.maxY, "Fresh encryption caption must remain below its icon")
        } catch { finish(.failure(error)); return }
        Settings.showSendButton = true
        // A text view invalidates its intrinsic size asynchronously. Exercise
        // the complete window/layout lifecycle before comparing its widths.
        guard let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) else {
            finish(.failure(NSError(domain: "ComposerInputChecks", code: 2, userInfo: [NSLocalizedDescriptionKey: "Native composer checks require a visible window"])))
            return
        }
        window.addSubview(host)
        let bar = ChatViewInputBar()
        let send = UIButton(type: .custom)
        let delegate = Delegate()
        bar.delegate = delegate
        bar.installSendButton(send)
        host.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
        bar.text = "A draft that must survive switching input modes."
        bar.encryptionButton.setTitle("OpenPGP", for: .normal)
        bar.encryptionButton.setImage(BlabberIconStyle.image(systemName: "lock.fill"), for: .normal)
        host.layoutIfNeeded()
        bar.layoutIfNeeded()
        let visibleWidth = bar.inputTextView.bounds.width
        print("Composer initial input width:", visibleWidth)
        do {
            let button = bar.encryptionButton
            try check(abs(button.bounds.width - button.bounds.height) < 0.5 && button.bounds.width >= 44, "Encryption control must be a finger-sized square")
            try check(button.titleLabel!.frame.minY >= button.imageView!.frame.maxY, "Encryption caption must be below the lock")
            try check(button.bounds.contains(button.titleLabel!.frame), "OpenPGP label must fit within the square")
            try check(button.layer.cornerRadius == bar.inputTextView.layer.cornerRadius && button.layer.borderWidth == bar.inputTextView.layer.borderWidth, "Encryption and text input must share border styling")
            try check(!send.isHidden && bar.inputTextView.returnKeyType == .default, "Visible send button must use a newline Return key")
            try check(bar.textView(bar.inputTextView, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "\n"), "Visible button must allow newline insertion")
            try check(delegate.sends == 0, "Visible button must never send on Return")
        } catch { finish(.failure(error)); return }
        Settings.showSendButton = false
        DispatchQueue.main.async {
            host.layoutIfNeeded()
            bar.layoutIfNeeded()
            do {
                try check(send.isHidden && bar.inputTextView.returnKeyType == .send, "Changing the preference must update an existing composer's button and keyboard")
                try check(abs(bar.inputTextView.bounds.width - visibleWidth - 56) < 1, "Hiding send must return its reserved space to the editor")
                try check(bar.text == "A draft that must survive switching input modes.", "Switching send mode must preserve the draft")
                try check(!bar.textView(bar.inputTextView, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "\n") && delegate.sends == 1, "Hidden button must dispatch Return once without inserting a newline")
                try check(bar.textView(bar.inputTextView, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "pasted\nmultiple lines") && delegate.sends == 1, "Pasting multiline text must not send it")
                let composing = ComposingTextView()
                composing.text = "composition"
                try check(bar.textView(composing, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "\n") && delegate.sends == 1, "Confirming an IME composition must not send the message")
            } catch { finish(.failure(error)); return }
            Settings.showSendButton = true
            DispatchQueue.main.async {
                host.layoutIfNeeded()
                bar.layoutIfNeeded()
                do {
                    try check(!send.isHidden && bar.inputTextView.returnKeyType == .default, "Re-enabling send must restore button and newline mode")
                    try check(abs(bar.inputTextView.bounds.width - visibleWidth) < 1, "Re-enabling send must restore its layout space (initial \(visibleWidth), restored \(bar.inputTextView.bounds.width), container \(bar.bounds.width))")
                    print("Composer: vertical encryption label, shared borders, live send-mode changes, Return dispatch, IME and multiline paste PASS")
                    finish(.success(()))
                } catch { finish(.failure(error)) }
            }
        }
    }
}
