import UIKit

struct ChatMenuAction {
    let title: String
    let symbol: String
    var enabled = true
    let perform: () -> Void
}

extension BaseChatViewController {
    func installChatActionMenu() {
        let button = BlabberIconButton(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        button.setImage(BlabberIconStyle.image(systemName: "line.3.horizontal"), for: .normal)
        button.accessibilityIdentifier = "chat-actions-menu"
        button.accessibilityLabel = NSLocalizedString("Chat actions", comment: "hamburger menu")
        button.tintColor = BlabberHeaderStyle.foreground
        if #available(iOS 14.0, *) {
            button.menu = UIMenu(title: "", children: chatMenuActions().map { action in
                UIAction(title: action.title, image: BlabberIconStyle.image(systemName: action.symbol), attributes: action.enabled ? [] : .disabled) { _ in action.perform() }
            })
            button.showsMenuAsPrimaryAction = true
        } else {
            button.addTarget(self, action: #selector(showChatActionSheet(_:)), for: .touchUpInside)
        }
        navigationItem.rightBarButtonItems = [UIBarButtonItem(customView: button)]
    }

    private func chatMenuActions() -> [ChatMenuAction] {
        var actions = additionalChatMenuActions()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            actions.append(ChatMenuAction(title: NSLocalizedString("Camera", comment: ""), symbol: "camera.fill") { [weak self] in self?.selectPhoto(.camera) })
        }
        actions.append(ChatMenuAction(title: NSLocalizedString("Photos and videos", comment: "chat action"), symbol: "photo") { [weak self] in
            if #available(iOS 14.0, *) { self?.selectPhotoFromLibrary() }
            else { self?.selectPhoto(.photoLibrary) }
        })
        actions.append(ChatMenuAction(title: NSLocalizedString("Files", comment: "chat action"), symbol: "doc.fill") { [weak self] in self?.selectFile() })
        actions.append(ChatMenuAction(title: NSLocalizedString("Voice message", comment: "chat action"), symbol: "mic.fill") { [weak self] in
            guard let self = self else { return }
            self.chatViewInputBar.voiceRecordingView.controller = self
            self.chatViewInputBar.startRecordingVoiceMessage(self)
        })
        actions.append(ChatMenuAction(title: NSLocalizedString("Share location", comment: "chat action"), symbol: "mappin.and.ellipse") { [weak self] in
            guard let self = self else { return }
            self.shareLocation(self)
        })
        actions.append(ChatMenuAction(title: NSLocalizedString("Draw a sketch", comment: "chat action"), symbol: "pencil.tip.crop.circle") { [weak self] in self?.openSketch() })
        return actions
    }

    @objc private func showChatActionSheet(_ sender: UIButton) {
        let sheet = UIAlertController(title: NSLocalizedString("Chat actions", comment: "hamburger menu"), message: nil, preferredStyle: .actionSheet)
        for action in chatMenuActions() {
            let item = UIAlertAction(title: action.title, style: .default) { _ in action.perform() }
            item.isEnabled = action.enabled
            sheet.addAction(item)
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.sourceView = sender
        sheet.popoverPresentationController?.sourceRect = sender.bounds
        sheet.popoverPresentationController?.permittedArrowDirections = .up
        present(sheet, animated: true)
    }

    private func openSketch() {
        guard checkIfEnabledOrAsk(completionHandler: { [weak self] in self?.openSketch() }) else { return }
        let sketch = SketchViewController()
        sketch.onSend = { [weak self] file in
            guard let self = self else { try? FileManager.default.removeItem(at: file); return }
            self.uploadSketch(file)
        }
        let navigation = UINavigationController(rootViewController: sketch)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
    }
}
