import UIKit

/// A scrollable native text selection surface, independent of the reaction menu.
final class MessageTextSelectionController: UIViewController, UITextViewDelegate {
    let textView = UITextView()
    private let message: String
    private let onQuote: (String) -> Void
    private lazy var quoteButton = UIBarButtonItem(title: NSLocalizedString("Quote selection", comment: "quote selected message text"), style: .done, target: self, action: #selector(quote))

    init(message: String, onQuote: @escaping (String) -> Void) {
        self.message = message; self.onQuote = onQuote
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { return nil }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Select text", comment: "message text selection")
        view.backgroundColor = .systemBackground
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 24, right: 12)
        textView.accessibilityIdentifier = "messageQuoteTextSelection"
        textView.text = message
        textView.delegate = self
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = quoteButton
        quoteButton.accessibilityIdentifier = "quoteMessageSelection"
        quoteButton.isEnabled = false
    }
    func textViewDidChangeSelection(_ textView: UITextView) {
        quoteButton.isEnabled = MessageQuote.selectedText(in: textView.text, range: textView.selectedRange) != nil
    }
    @objc private func cancel() { dismiss(animated: true) }
    @objc func quote() {
        guard let selection = MessageQuote.selectedText(in: textView.text, range: textView.selectedRange) else { return }
        dismiss(animated: true) { [onQuote] in onQuote(selection) }
    }
}
