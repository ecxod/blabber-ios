import UIKit
import PencilKit

final class SketchViewController: UIViewController, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    var onSend: ((URL) -> Void)?
    private let drawingToolbar = UIToolbar()
    private var picker: PKToolPicker?
    private var sendButton: UIBarButtonItem!
    private var undoButton: UIBarButtonItem!
    private var redoButton: UIBarButtonItem!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Sketch", comment: "drawing canvas title")
        view.backgroundColor = .white
        // The sent PNG has a white background, including in the app's dark mode.
        canvas.overrideUserInterfaceStyle = .light
        canvas.backgroundColor = .white
        canvas.isOpaque = true
        canvas.delegate = self
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.accessibilityIdentifier = "chat-sketch-canvas"
        canvas.accessibilityLabel = NSLocalizedString("Draw here with your finger", comment: "drawing canvas accessibility")
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        if #available(iOS 14.0, *) { canvas.drawingPolicy = .anyInput }
        else { canvas.allowsFingerDrawing = true }
        view.addSubview(canvas)
        drawingToolbar.translatesAutoresizingMaskIntoConstraints = false
        drawingToolbar.tintColor = BlabberHeaderStyle.foreground
        drawingToolbar.barTintColor = BlabberHeaderStyle.background
        view.addSubview(drawingToolbar)
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            drawingToolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            drawingToolbar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            drawingToolbar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            drawingToolbar.heightAnchor.constraint(equalToConstant: 48),
            canvas.topAnchor.constraint(equalTo: drawingToolbar.bottomAnchor),
            canvas.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        sendButton = UIBarButtonItem(title: NSLocalizedString("Send", comment: ""), style: .done, target: self, action: #selector(send))
        navigationItem.rightBarButtonItem = sendButton
        undoButton = UIBarButtonItem(image: BlabberIconStyle.image(systemName: "arrow.uturn.backward"), style: .plain, target: self, action: #selector(undo))
        undoButton.accessibilityLabel = NSLocalizedString("Undo", comment: "drawing action")
        redoButton = UIBarButtonItem(image: BlabberIconStyle.image(systemName: "arrow.uturn.forward"), style: .plain, target: self, action: #selector(redo))
        redoButton.accessibilityLabel = NSLocalizedString("Redo", comment: "drawing action")
        let clear = UIBarButtonItem(image: BlabberIconStyle.image(systemName: "trash"), style: .plain, target: self, action: #selector(clear))
        clear.accessibilityLabel = NSLocalizedString("Clear sketch", comment: "drawing action")
        drawingToolbar.items = [undoButton, UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), redoButton, UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), clear]
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if #available(iOS 14.0, *) { picker = PKToolPicker() }
        else if let window = view.window { picker = PKToolPicker.shared(for: window) }
        picker?.addObserver(canvas)
        picker?.setVisible(true, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .NSUndoManagerDidUndoChange, object: canvas.undoManager)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .NSUndoManagerDidRedoChange, object: canvas.undoManager)
    }
    override func viewWillDisappear(_ animated: Bool) {
        picker?.setVisible(false, forFirstResponder: canvas)
        picker?.removeObserver(canvas)
        NotificationCenter.default.removeObserver(self)
        super.viewWillDisappear(animated)
    }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { refresh() }
    @objc private func refresh() {
        sendButton?.isEnabled = !canvas.drawing.bounds.isEmpty && !canvas.drawing.bounds.isNull
        undoButton?.isEnabled = canvas.undoManager?.canUndo ?? false
        redoButton?.isEnabled = canvas.undoManager?.canRedo ?? false
    }
    @objc private func undo() { canvas.undoManager?.undo(); refresh() }
    @objc private func redo() { canvas.undoManager?.redo(); refresh() }
    @objc private func clear() {
        guard !canvas.drawing.bounds.isEmpty else { return }
        confirmDiscard { [weak self] in self?.replaceDrawing(PKDrawing()) }
    }
    private func replaceDrawing(_ drawing: PKDrawing) {
        let previous = canvas.drawing
        canvas.undoManager?.registerUndo(withTarget: self) { target in target.replaceDrawing(previous) }
        canvas.drawing = drawing
        refresh()
    }
    @objc private func cancel() {
        if canvas.drawing.bounds.isEmpty { dismiss(animated: true) }
        else { confirmDiscard { [weak self] in self?.dismiss(animated: true) } }
    }
    private func confirmDiscard(_ action: @escaping () -> Void) {
        let alert = UIAlertController(title: NSLocalizedString("Discard sketch?", comment: "drawing confirmation"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Discard", comment: "drawing confirmation"), style: .destructive) { _ in action() })
        present(alert, animated: true)
    }

    /// Cropped, bounded and opaque PNG, preserving line art without JPEG loss.
    static func image(drawing: PKDrawing) -> UIImage? {
        guard !drawing.bounds.isEmpty, !drawing.bounds.isNull else { return nil }
        let bounds = drawing.bounds.insetBy(dx: -16, dy: -16).integral
        let scale = min(2, 2048 / max(bounds.width, bounds.height))
        guard scale.isFinite, scale > 0 else { return nil }
        let size = CGSize(width: min(2048, ceil(bounds.width * scale)), height: min(2048, ceil(bounds.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var result: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let source = drawing.image(from: bounds, scale: scale)
            result = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
                source.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        return result
    }
    @objc private func send() {
        guard let data = Self.image(drawing: canvas.drawing)?.pngData() else { return }
        do {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Blabber-Sketch-" + UUID().uuidString + ".png")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            sendButton.isEnabled = false
            let callback = onSend
            onSend = nil
            dismiss(animated: true) { callback?(file) }
        } catch {
            let alert = UIAlertController(title: NSLocalizedString("Sketch could not be saved", comment: "drawing error"), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
            present(alert, animated: true)
        }
    }
}
