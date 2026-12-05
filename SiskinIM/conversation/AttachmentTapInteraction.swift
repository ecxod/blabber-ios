import UIKit

/// Keep attachment hit testing out of UITableViewCell's optional gesture hooks.
/// The SDK declares those hooks, but its superclass need not implement them.
final class AttachmentTapInteraction: NSObject, UIGestureRecognizerDelegate {
    let recognizer: UITapGestureRecognizer;

    init(on view: UIView, target: Any?, action: Selector?) {
        recognizer = UITapGestureRecognizer(target: target, action: action);
        super.init();
        recognizer.cancelsTouchesInView = false;
        recognizer.numberOfTapsRequired = 1;
        recognizer.delegate = self;
        view.addGestureRecognizer(recognizer);
    }

    static func acceptsTouch(on view: UIView?) -> Bool {
        var candidate = view;
        while let current = candidate {
            if current is UIControl { return false };
            candidate = current.superview;
        }
        return true;
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        return Self.acceptsTouch(on: touch.view);
    }
}
