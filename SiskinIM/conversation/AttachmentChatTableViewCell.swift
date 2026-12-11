//
// AttachmentChatTableViewCell.swift
//
// Siskin IM
// Copyright (C) 2019 "Tigase, Inc." <office@tigase.com>
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. Look for COPYING file in the top folder.
// If not, see https://www.gnu.org/licenses/.
//

import UIKit
import MobileCoreServices
import Martin
import AVFoundation

class AttachmentChatTableViewCell: BaseChatTableViewCell, UIContextMenuInteractionDelegate {
    
    @IBOutlet var customView: UIView!;

    override func layoutMessageContent(in bubble: UIView, views: [UIView], constraints: [NSLayoutConstraint]) {
        let stack = UIStackView(arrangedSubviews: [customView!, makeMetadataFooter()])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12)
        ])
    }
    
    override var backgroundColor: UIColor? {
        didSet {
            customView?.backgroundColor = backgroundColor;
        }
    }
    
    private var attachmentTapInteraction: AttachmentTapInteraction?;
    
    private var item: ConversationEntry?;
    private var pendingKeyOpenID: Int?
    
    private var linkView: UIView? {
        didSet {
            if let old = oldValue, let new = linkView {
                guard old != new else {
                    return;
                }
            }
            if let view = oldValue {
                view.removeFromSuperview();
            }
            if let view = linkView {
                self.customView.addSubview(view);
                if #available(iOS 13.0, *) {
                    view.addInteraction(UIContextMenuInteraction(delegate: self));
                }
            }
        }
    }
    
    override func awakeFromNib() {
        super.awakeFromNib();
        attachmentTapInteraction = AttachmentTapInteraction(on: customView, target: self, action: #selector(tapGestureDidFire));

        customView.addInteraction(UIContextMenuInteraction(delegate: self));
        NotificationCenter.default.addObserver(self, selector: #selector(localFileAvailable(_:)), name: DownloadStore.FILE_AVAILABLE, object: nil);
    }

    @objc private func localFileAvailable(_ notification: Notification) {
        guard let id = notification.object as? String, let item = item, id == "\(item.id)" else { return };
        if pendingKeyOpenID == item.id {
            pendingKeyOpenID = nil
            if window != nil, let file = DownloadStore.instance.url(for: id), OpenPGPChatKey.isCandidate(file: file) {
                open(url: file, preview: true)
            }
        }
        NotificationCenter.default.post(name: ConversationLogController.REFRESH_CELL, object: self);
    }

    func set(item: ConversationEntry, url: String, appendix: ChatAttachmentAppendix) {
        if self.item?.id != item.id { pendingKeyOpenID = nil }
        self.item = item;
        super.set(item: item);
        
        self.customView?.isOpaque = false;
//        self.customView?.backgroundColor = self.backgroundColor;
        
        guard case let .attachment(url, appendix) = item.payload else {
            return;
        }
        
        documentController = nil;
        let attachmentInfo = (linkView as? AttachmentContentView) ?? AttachmentContentView(frame: .zero);
        if linkView !== attachmentInfo {
            linkView = attachmentInfo;
            NSLayoutConstraint.activate([
                attachmentInfo.leadingAnchor.constraint(equalTo: customView.leadingAnchor),
                attachmentInfo.trailingAnchor.constraint(equalTo: customView.trailingAnchor),
                attachmentInfo.topAnchor.constraint(equalTo: customView.topAnchor),
                attachmentInfo.bottomAnchor.constraint(equalTo: customView.bottomAnchor)
            ]);
        };
        attachmentInfo.onDownload = { [weak self] in
            guard let self = self, let item = self.item else { return };
            self.download(for: item);
        };
        attachmentInfo.set(item: item, url: url, appendix: appendix);
        if appendix.state == .new, DownloadStore.instance.url(for: "\(item.id)") == nil {
            let sizeLimit = Settings.fileDownloadSizeLimit;
            let knownSender = item.conversation.account == item.conversation.jid || (DBRosterStore.instance.item(for: item.conversation.account, jid: JID(item.conversation.jid))?.subscription ?? .none).isFrom
                || DBChatStore.instance.conversation(for: item.conversation.account, with: item.conversation.jid) is Room;
            if sizeLimit > 0 && knownSender {
                _ = DownloadManager.instance.download(item: item, url: url,
                    maxSize: sizeLimit >= Int.max ? Int64.max : Int64(sizeLimit * 1024 * 1024));
            };
        };
        attachmentInfo.progress(show: DownloadManager.instance.downloadInProgress(for: item));
    }
    
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        if #available(iOS 14.0, *), let item = item, MessageReactionStore.shared.target(for: item) != nil { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { suggestedActions -> UIMenu? in
            return self.prepareContextMenu();
        };
    }
    
    func prepareContextMenu(includeReactions: Bool = true, perform: ((@escaping () -> Void) -> Void)? = nil) -> UIMenu {
        guard let item = self.item, case .attachment(let url, _) = item.payload else {
            return UIMenu(title: "");
        }
        
        let dispatch: (@escaping () -> Void) -> Void = perform ?? { $0() }
        func makeAction(title: String, image: UIImage?, attributes: UIMenuElement.Attributes = [], handler: @escaping UIActionHandler) -> UIAction {
            UIAction(title: title, image: image, attributes: attributes) { action in
                dispatch {
                    guard self.item?.id == item.id else { return }
                    handler(action)
                }
            }
        }
        if let localUrl = DownloadStore.instance.url(for: "\(item.id)") {
            var items: [UIMenuElement] = [
                makeAction(title: NSLocalizedString("Preview", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "eye.fill"), handler: { action in
                    self.open(url: localUrl, preview: true);
                }),
                makeAction(title: NSLocalizedString("Copy", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "doc.on.doc"), handler: { action in
                    UIPasteboard.general.strings = [url];
                    UIPasteboard.general.string = url;
                }),
                makeAction(title: NSLocalizedString("Share…", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "square.and.arrow.up"), handler: { action in
                    self.open(url: localUrl, preview: false);
                }),
                makeAction(title: NSLocalizedString("Delete", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "trash"), attributes: [.destructive], handler: { action in
                    DownloadStore.instance.deleteFile(for: "\(item.id)");
                    DBChatHistoryStore.instance.updateItem(for: item.conversation, id: item.id, updateAppendix: { appendix in
                        appendix.state = .removed;
                    })
                }),
                makeAction(title: NSLocalizedString("More…", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "ellipsis"), handler: { action in
                    NotificationCenter.default.post(name: Notification.Name("tableViewCellShowEditToolbar"), object: self);
                })
            ];
            if item.state.isError && item.state.direction == .outgoing {
                items.append(makeAction(title: NSLocalizedString("Delete failed message", comment: "delete local error bubble"), image: BlabberIconStyle.image(systemName: "trash"), attributes: .destructive) { _ in DBChatHistoryStore.instance.remove(item: item) })
            }
            if includeReactions, let host = reactionHost, let reaction = MessageReactionsViewController.menu(item: item, host: host) { items.insert(reaction, at: 0) }
            return UIMenu(title: "", image: nil, identifier: nil, options: [], children: items);
        } else {
            var items: [UIMenuElement] = [
                makeAction(title: NSLocalizedString("Copy", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "doc.on.doc"), handler: { action in
                    UIPasteboard.general.strings = [url];
                    UIPasteboard.general.string = url;
                }),
                makeAction(title: NSLocalizedString("Download", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "square.and.arrow.down"), handler: { action in
                    self.download(for: item);
                }),
                makeAction(title: NSLocalizedString("More…", comment: "attachment cell context action"), image: BlabberIconStyle.image(systemName: "ellipsis"), handler: { action in
                    NotificationCenter.default.post(name: Notification.Name("tableViewCellShowEditToolbar"), object: self);
                })
            ];
            if item.state.isError && item.state.direction == .outgoing {
                items.append(makeAction(title: NSLocalizedString("Delete failed message", comment: "delete local error bubble"), image: BlabberIconStyle.image(systemName: "trash"), attributes: .destructive) { _ in DBChatHistoryStore.instance.remove(item: item) })
            }
            if includeReactions, let host = reactionHost, let reaction = MessageReactionsViewController.menu(item: item, host: host) { items.insert(reaction, at: 0) }
            return UIMenu(title: "", image: nil, identifier: nil, options: [], children: items);
        }
    }
    
    override func prepareForReuse() {
        super.prepareForReuse();
        (self.linkView as? AttachmentContentView)?.prepareForReuse();
        item = nil;
        pendingKeyOpenID = nil
        documentController = nil;
    }
        
    @objc func tapGestureDidFire(_ recognizer: UITapGestureRecognizer) {
        downloadOrOpen();
    }
    
    var documentController: UIDocumentInteractionController? {
        didSet { documentController?.delegate = self }
    }

    private func presentationController() -> UIViewController? {
        var controller = (UIApplication.shared.delegate as? AppDelegate)?.window?.rootViewController;
        while let presented = controller?.presentedViewController { controller = presented };
        return controller;
    }
    
    func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
        return presentationController()!;
    }
    
    func open(url: URL, preview: Bool) {
        if let item = item, OpenPGPLegacyPayload.isEncryptedAttachment(filename: url.lastPathComponent),
           !OpenPGPChatKey.isCandidate(file: url) {
            download(for: item)
            return
        }
        if preview, let item = item, OpenPGPChatKey.isCandidate(file: url), let owner = presentationController() {
            let conversation = DBChatStore.instance.conversation(for: item.conversation.account, with: item.conversation.jid)
            let suggested = conversation is Room || conversation is Channel ? nil : item.conversation.jid
            OpenPGPKeysViewController.presentChatImport(file: url, account: item.conversation.account, suggestedOwner: suggested, on: owner)
            return
        }
        let documentController = UIDocumentInteractionController(url: url);
        documentController.delegate = self;
        if preview && documentController.presentPreview(animated: true) {
            self.documentController = documentController;
        } else if documentController.presentOptionsMenu(from: bounds, in: self, animated: true) {
            self.documentController = documentController;
        }
    }
    
    func download(for item: ConversationEntry) {
        guard let item = self.item, case .attachment(let url, _) = item.payload else {
            return;
        }
        // Inspect after an explicit download too, even if a key has no filename
        // extension/MIME hint. Ordinary files never open the import dialog.
        pendingKeyOpenID = item.id
        _ = DownloadManager.instance.download(item: item, url: url, maxSize: Int64.max);
        (self.linkView as? AttachmentContentView)?.progress(show: true);
    }
    
    private func downloadOrOpen() {
        guard let item = self.item else {
            return;
        }
        if let localUrl = DownloadStore.instance.url(for: "\(item.id)") {
//            let tmpUrl = FileManager.default.temporaryDirectory.appendingPathComponent(localUrl.lastPathComponent);
//            try? FileManager.default.copyItem(at: localUrl, to: tmpUrl);
            open(url: localUrl, preview: true);
        } else {
            let alert = UIAlertController(title: NSLocalizedString("Download", comment: "confirmation dialog title"), message: NSLocalizedString("File is not available locally. Should it be downloaded?", comment: "confirmation dialog body"), preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("Yes", comment: "button label"), style: .default, handler: { (action) in
                self.download(for: item);
            }))
            alert.addAction(UIAlertAction(title: NSLocalizedString("No", comment: "button label"), style: .cancel, handler: nil));
            if let controller = presentationController() {
                controller.present(alert, animated: true, completion: nil);
            }
        }
    }
        
}

extension FileManager {
    public func fileExtension(forUTI utiString: String) -> String? {
        guard
            let cfFileExtension = UTTypeCopyPreferredTagWithClass(utiString as CFString, kUTTagClassFilenameExtension)?.takeRetainedValue() else
        {
            return nil
        }

        return cfFileExtension as String
    }
}

extension UIImage {
    class func icon(forFile url: URL, mimeType: String?) -> UIImage? {
        let controller = UIDocumentInteractionController(url: url);
        if mimeType != nil, let uti = UTTypeCreatePreferredIdentifierForTag(kUTTagClassMIMEType, mimeType! as CFString, nil)?.takeRetainedValue() as String? {
            controller.uti = uti;
        }
        if controller.icons.count == 0 {
            controller.uti = "public.data";
        }
        let icons = controller.icons;
        return icons.last;
    }

    class func icon(forUTI utiString: String) -> UIImage? {
        let controller = UIDocumentInteractionController(url: URL(fileURLWithPath: "temp.file"));
        controller.uti = utiString;
        if controller.icons.count == 0 {
            controller.uti = "public.data";
        }
        let icons = controller.icons;
        return icons.last;
    }
    
}
