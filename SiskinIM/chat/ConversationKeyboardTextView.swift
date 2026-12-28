import UIKit
import CryptoKit

protocol ComposerResizableAttachment {
    func resize(width: CGFloat)
}

/// UIKit remembers the user's keyboard language/layout for this stable context.
/// Do not force textInputMode: that would override the user's globe-key choice.
final class ConversationKeyboardTextView: UITextView {
    private var chatKeyboardContextID: String?
    private var measuredWidth: CGFloat = 0
    private var selectionRevealPending = false

    // Scrolling stays enabled even for short drafts. Supply the intrinsic height
    // ourselves so Auto Layout can grow the composer and then cap its viewport.
    var maximumHeight: CGFloat = 180 {
        didSet {
            guard abs(maximumHeight - oldValue) > 0.5 else { return }
            invalidateIntrinsicContentSize()
            revealSelectionAfterLayout()
        }
    }

    override var intrinsicContentSize: CGSize {
        guard bounds.width > 0 else { return CGSize(width: UIView.noIntrinsicMetric, height: 56) }
        return CGSize(width: UIView.noIntrinsicMetric, height: max(56, min(maximumHeight, laidOutTextHeight)))
    }

    private var laidOutTextHeight: CGFloat {
        layoutManager.ensureLayout(for: textContainer)
        let bottom = max(layoutManager.usedRect(for: textContainer).maxY, layoutManager.extraLineFragmentRect.maxY)
        return ceil(bottom + textContainerInset.top + textContainerInset.bottom)
    }

    override var contentSize: CGSize {
        didSet {
            if abs(contentSize.height - oldValue.height) > 0.5 { invalidateIntrinsicContentSize() }
        }
    }

    override var text: String! {
        didSet {
            invalidateIntrinsicContentSize()
            revealSelectionAfterLayout()
        }
    }

    override func layoutSubviews() {
        if abs(bounds.width - measuredWidth) > 0.5 {
            measuredWidth = bounds.width
            textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, _, _ in
                (value as? ComposerResizableAttachment)?.resize(width: bounds.width)
            }
            invalidateIntrinsicContentSize()
            revealSelectionAfterLayout()
        }
        super.layoutSubviews()
        // TextKit's estimated content size can lag behind a width change. Use
        // the complete layout so the last line remains reachable immediately.
        let height = laidOutTextHeight
        if abs(contentSize.height - height) > 0.5 {
            contentSize = CGSize(width: bounds.width, height: height)
        }
    }

    func revealSelectionAfterLayout() {
        guard !selectionRevealPending else { return }
        selectionRevealPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.selectionRevealPending = false
            guard self.window != nil else { return }
            // Apply the composer's new height before asking UIKit to reveal the
            // selection. Do this only for edits/selection or viewport changes;
            // ordinary drag scrolling must not snap back to the caret.
            self.superview?.superview?.layoutIfNeeded()
            self.layoutIfNeeded()
            self.layoutManager.ensureLayout(for: self.textContainer)
            if let selection = self.selectedTextRange {
                let caret = self.caretRect(for: selection.end).insetBy(dx: 0, dy: -4)
                let inset = self.adjustedContentInset
                var offset = self.contentOffset.y
                if caret.maxY > self.bounds.maxY - inset.bottom {
                    offset = caret.maxY - self.bounds.height + inset.bottom
                } else if caret.minY < self.bounds.minY + inset.top {
                    offset = caret.minY - inset.top
                }
                let bottom = max(-inset.top, self.contentSize.height - self.bounds.height + inset.bottom)
                offset = min(bottom, max(-inset.top, offset))
                // UITextView can defer scrollRectToVisible while it animates a
                // selection change. Apply the final offset without animation.
                self.setContentOffset(CGPoint(x: self.contentOffset.x, y: offset), animated: false)
            }
        }
    }

    override var textInputContextIdentifier: String? { chatKeyboardContextID }

    func setConversation(account: String, peer: String) {
        // Include the account and peer without putting either JID into the key.
        let value = "\(account.utf8.count):\(account)\(peer.utf8.count):\(peer)"
        let digest = SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
        let context = "blabber.chat-keyboard." + digest
        guard context != chatKeyboardContextID else { return }
        let wasEditing = isFirstResponder
        if wasEditing { resignFirstResponder() }
        chatKeyboardContextID = context
        if wasEditing { becomeFirstResponder() }
    }
}
