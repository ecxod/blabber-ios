//
// BaseChatViewController.swift
//
// Siskin IM
// Copyright (C) 2016 "Tigase, Inc." <office@tigase.com>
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
import UserNotifications
import Martin
import Combine

class BaseChatViewController: UIViewController, UITextViewDelegate, ChatViewInputBarDelegate {

    @IBOutlet var containerView: UIView!;

    func additionalChatMenuActions() -> [ChatMenuAction] { [] }
    
    var conversationLogController: ConversationLogController? {
        didSet {
            self.conversationLogController?.conversation = self.conversation;
        }
    }
    
    @IBInspectable var animateScrollToBottom: Bool = true;
    
    var sendMessageButton: UIButton?;
    
    var conversation: Conversation! {
        didSet {
            conversationLogController?.conversation = conversation;
            chatViewInputBar.quoteConversation = conversation
            if let conversation = conversation {
                (chatViewInputBar.inputTextView as? ConversationKeyboardTextView)?.setConversation(account: conversation.account.stringValue, peer: conversation.jid.stringValue)
            }
        }
    }
    var initialMessageID: Int? {
        didSet { conversationLogController?.initialMessageID = initialMessageID }
    }
        
    private(set) var correctedMessageOriginId: String?;
    
    var progressBar: UIProgressView?;

    var askMediaQuality: Bool = false;
    
    var messageText: String? {
        get {
            return chatViewInputBar.text;
        }
        set {
            chatViewInputBar.text = newValue;
            if newValue == nil {
                self.correctedMessageOriginId = nil;
            }
        }
    }
        
    let chatViewInputBar = ChatViewInputBar();
    
    private var cancellables: Set<AnyCancellable> = [];
    private var noticeView: UIView?;

    var selectedEncryption: ChatEncryption {
        if let chat = conversation as? Chat { return chat.options.encryption ?? Settings.messageEncryption };
        if let room = conversation as? Room { return room.options.encryption ?? (room.features.contains(.omemo) ? Settings.messageEncryption : .none) };
        return .none;
    }
    private var availableEncryptions: [ChatEncryption] {
        if let chat = conversation as? Chat { return chat.isSelfChat ? [.openpgp, .openpgpLegacy, .omemo, .none] : [.openpgp, .openpgpLegacy, .omemo, .otr, .none] };
        if let room = conversation as? Room {
            var choices: [ChatEncryption] = [];
            if room.features.contains(.openpgp) { choices += [.openpgp, .openpgpLegacy] };
            if room.features.contains(.omemo) { choices.append(.omemo) };
            return choices + [.none];
        };
        return [.none];
    }
    
    func conversationTableViewDelegate() -> UITableViewDelegate? {
        return nil;
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(sendFailureNotice(_:)), name: TransientSendFailure.changed, object: nil)
        MessageSearchResultsController.install(on: self, account: conversation.account, jid: conversation.jid) { [weak self] entry in
            guard let self = self else { return }
            MessageSearchResultsController.finishSelection(on: self) { [weak self] in
                self?.conversationLogController?.dataSource.loadItems(.with(id: entry.id, overhead: 50))
            }
        }
        chatViewInputBar.placeholder = String.localizedStringWithFormat(NSLocalizedString("from %@…", comment: "conversation view input field placeholder"), conversation.account.stringValue);

        updateSidebarButton();
        navigationItem.leftItemsSupplementBackButton = true;

        self.view.addSubview(chatViewInputBar);

        if let bottomTableViewConstraint = self.view.constraints.first(where: { $0.firstAnchor == containerView.bottomAnchor || $0.secondAnchor == containerView.bottomAnchor }) {
            bottomTableViewConstraint.isActive = false;
            self.view.removeConstraint(bottomTableViewConstraint);
        }
        
        NSLayoutConstraint.activate([
            chatViewInputBar.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            chatViewInputBar.topAnchor.constraint(equalTo: containerView.bottomAnchor),
            chatViewInputBar.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            chatViewInputBar.trailingAnchor.constraint(equalTo: self.view.trailingAnchor)
        ]);

        chatViewInputBar.setNeedsLayout();
                
        chatViewInputBar.delegate = self;
        chatViewInputBar.encryptionButton.addTarget(self, action: #selector(showEncryptionOptions(_:)), for: .touchUpInside);
        if let chat = conversation as? Chat {
            chat.optionsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEncryptionControl() }.store(in: &cancellables);
        } else if let room = conversation as? Room {
            room.optionsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEncryptionControl() }.store(in: &cancellables);
        };
        conversation.featuresPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEncryptionControl() }.store(in: &cancellables);
        Settings.$messageEncryption.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEncryptionControl() }.store(in: &cancellables);
        refreshEncryptionControl();
        
        let sendMessageButton = UIButton(type: .custom);
        sendMessageButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4);
        sendMessageButton.setImage(BlabberIconStyle.image(systemName: "paperplane.fill"), for: .normal);
        sendMessageButton.addTarget(self, action: #selector(sendMessageClicked(_:)), for: .touchUpInside);
        sendMessageButton.contentMode = .scaleToFill;
        sendMessageButton.tintColor = UIColor(named: "tintColor");

        self.sendMessageButton = sendMessageButton;
        chatViewInputBar.installSendButton(sendMessageButton);
        
        setColors();
        DBChatStore.instance.conversationsEventsPublisher.sink(receiveValue: { [weak self] event in
            switch event {
            case .destroyed(let conversation):
                DispatchQueue.main.async {
                    self?.closed(conversation: conversation);
                }
            case .created(_):
                break;
            }
        }).store(in: &cancellables);
    }
    func refreshEncryptionControl() {
        let button = chatViewInputBar.encryptionButton;
        let mode = selectedEncryption;
        let title: String = mode == .otr ? "OTR" : mode == .openpgpLegacy ? "PGP" : (mode == .openpgp ? "OpenPGP" : (mode == .omemo ? "OMEMO" : NSLocalizedString("Off", comment: "encryption disabled")));
        button.setTitle(title, for: .normal);
        button.setImage(BlabberIconStyle.image(systemName: mode == .none ? "lock.open.fill" : "lock.fill"), for: .normal);
        button.accessibilityValue = mode == .none ? NSLocalizedString("Without encryption", comment: "") : mode.description;
        if mode == .otr, let chat = conversation as? Chat {
            let state = OTRService.shared.snapshot(account: chat.account, peer: chat.jid)
            button.accessibilityValue = state.title
            button.setImage(BlabberIconStyle.image(systemName: state.secure && state.verified ? "lock.fill" : "lock.open.fill"), for: .normal)
            button.tintColor = state.secure && state.verified ? UIColor(named: "tintColor") : .systemOrange
        } else { button.tintColor = UIColor(named: "tintColor") }
        button.isEnabled = conversation is Chat || conversation is Room;
        if #available(iOS 14.0, *) {
            var actions: [UIMenuElement] = availableEncryptions.map { choice in
                UIAction(title: choice == .none ? NSLocalizedString("Without encryption", comment: "") : choice.description,
                         image: BlabberIconStyle.image(systemName: choice == .none ? "lock.open.fill" : "lock.fill"),
                         state: choice == mode ? .on : .off) { [weak self] _ in self?.selectEncryption(choice) };
            };
            if conversation is Chat {
                actions.append(UIAction(title: NSLocalizedString("Import public key", comment: ""), image: BlabberIconStyle.image(systemName: "key.fill")) { [weak self] _ in self?.importChatPublicKey() });
            };
            if mode == .otr {
                actions.append(UIAction(title: NSLocalizedString("OTR session and fingerprints", comment: "OTR menu"), image: BlabberIconStyle.image(systemName: "person.badge.key.fill")) { [weak self] _ in self?.showOTRSession() })
            }
            button.menu = UIMenu(title: NSLocalizedString("Message encryption", comment: ""), children: actions);
            button.showsMenuAsPrimaryAction = true;
        };
    }
    func selectEncryption(_ mode: ChatEncryption) {
        let completion = { DispatchQueue.main.async { self.refreshEncryptionControl(); self.encryptionSelectionChanged() } };
        if let chat = conversation as? Chat { chat.updateOptions({ $0.encryption = mode }, completionHandler: completion) }
        else if let room = conversation as? Room { room.updateOptions({ $0.encryption = mode }, completionHandler: completion) };
    }
    func encryptionSelectionChanged() { }
    func showOTRSession() {
        guard let chat = conversation as? Chat, !chat.isSelfChat else { return }
        navigationController?.pushViewController(OTRSessionViewController(account: chat.account, peer: chat.jid), animated: true)
    }
    private func importChatPublicKey() {
        guard let chat = conversation as? Chat else { return };
        let controller = OpenPGPKeysViewController(account: chat.account, contact: chat.jid, beginPublicImport: true, onPublicImport: { [weak self] in
            self?.selectEncryption(.openpgp);
            self?.navigationController?.popViewController(animated: true);
        });
        navigationController?.pushViewController(controller, animated: true);
    }
    @objc private func showEncryptionOptions(_ sender: UIButton) {
        if #available(iOS 14.0, *) { return };
        let alert = UIAlertController(title: NSLocalizedString("Message encryption", comment: ""), message: nil, preferredStyle: .actionSheet);
        for mode in availableEncryptions {
            alert.addAction(UIAlertAction(title: mode == .none ? NSLocalizedString("Without encryption", comment: "") : mode.description, style: .default) { [weak self] _ in self?.selectEncryption(mode) });
        };
        if conversation is Chat { alert.addAction(UIAlertAction(title: NSLocalizedString("Import public key", comment: ""), style: .default) { [weak self] _ in self?.importChatPublicKey() }) };
        if selectedEncryption == .otr { alert.addAction(UIAlertAction(title: NSLocalizedString("OTR session and fingerprints", comment: "OTR menu"), style: .default) { [weak self] _ in self?.showOTRSession() }) }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel));
        alert.popoverPresentationController?.sourceView = sender;
        alert.popoverPresentationController?.sourceRect = sender.bounds;
        present(alert, animated: true);
    }
    @objc private func sendFailureNotice(_ note: Notification) {
        guard note.userInfo?["account"] as? String == conversation.account.stringValue,
              note.userInfo?["jid"] as? String == conversation.jid.stringValue,
              viewIfLoaded?.window != nil else { return }
        if let draft = note.userInfo?["draft"] as? String {
            let current = messageText ?? ""
            messageText = current.isEmpty || draft.contains(current) ? draft : current + "\n" + draft
        }
        guard let error = note.object as? Error else { return }
        if OpenPGPKeyConflictPresenter.present(error, account: conversation.account, from: self) { return }
        showComposerNotice(error.localizedDescription)
    }
    @objc private func dismissComposerNotice() { noticeView?.removeFromSuperview(); noticeView = nil }

    func showComposerNotice(_ text: String) {
        noticeView?.removeFromSuperview();
        let notice = UIView();
        notice.translatesAutoresizingMaskIntoConstraints = false;
        notice.backgroundColor = .secondarySystemBackground;
        notice.layer.cornerRadius = 12;
        let label = UILabel(); label.translatesAutoresizingMaskIntoConstraints = false;
        label.numberOfLines = 0; label.font = UIFont.preferredFont(forTextStyle: .footnote); label.textColor = .label; label.text = text;
        notice.accessibilityIdentifier = "chatEncryptionNotice";
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismissComposerNotice))
        swipe.direction = [.left, .right, .up, .down]; notice.addGestureRecognizer(swipe)
        notice.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissComposerNotice)))
        notice.addSubview(label); view.addSubview(notice); noticeView = notice;
        NSLayoutConstraint.activate([
            notice.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            notice.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            notice.bottomAnchor.constraint(equalTo: chatViewInputBar.topAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: notice.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: notice.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: notice.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: notice.bottomAnchor, constant: -10)
        ]);
        UIAccessibility.post(notification: .announcement, argument: text);
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak notice] in
            notice?.removeFromSuperview();
            if self?.noticeView === notice { self?.noticeView = nil };
        };
    }
    
    @objc func shareLocation(_ sender: Any) {
        let controller = ShareLocationController();
        controller.conversation = self.conversation;
        let navController = UINavigationController(rootViewController: controller);
        navController.modalPresentationStyle = .pageSheet;
        self.present(navController, animated: true, completion: nil);
    }
    
    override func didReceiveMemoryWarning() {
        
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
   
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if let destination = segue.destination as? ConversationLogController {
            self.conversationLogController = destination;
            destination.initialMessageID = initialMessageID
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        setColors();
        
        if self.messageText?.isEmpty ?? true {
            DBChatStore.instance.messageDraft(for: conversation.account, with: conversation.jid, completionHandler: { text in
                DispatchQueue.main.async {
                    self.messageText = text;
                }
            })
        }
//        chatViewInputBar.becomeFirstResponder();
        NotificationCenter.default.addObserver(self, selector: #selector(ChatViewController.keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil);
        NotificationCenter.default.addObserver(self, selector: #selector(ChatViewController.keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil);
        
        animate();
        
    }
    
    private func closed(conversation: Conversation) {
        guard self.conversation.id == conversation.id else {
            return;
        }
        if let navigationController = self.navigationController {
            if navigationController.viewControllers.count == 1 {
                self.showDetailViewController(UIStoryboard(name: "Main", bundle: nil).instantiateViewController(withIdentifier: "emptyDetailViewController"), sender: self);
            } else {
                navigationController.popToRootViewController(animated: true);
            }
        } else {
            self.dismiss(animated: true, completion: nil);
        }
    }
        
    private func animate() {
        guard let coordinator = self.transitionCoordinator else {
            return;
        }
        coordinator.animate(alongsideTransition: { [weak self] context in
            self?.setColors();
        }, completion: nil);
    }
    
    private func setColors() {
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
        BlabberHeaderStyle.apply(toTitleView: navigationItem.titleView);
    }

    private func updateSidebarButton() {
        // A collapsed conversation already has its native Back button. Adding
        // the split-view control there consumes another title-sized slot.
        let showSidebar = traitCollection.horizontalSizeClass == .regular && splitViewController?.isCollapsed == false
        let item = showSidebar ? splitViewController?.displayModeButtonItem : nil
        if navigationItem.leftBarButtonItem !== item { navigationItem.leftBarButtonItem = item }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateSidebarButton()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated);
    }
        
    override func viewWillDisappear(_ animated: Bool) {
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillShowNotification, object: nil);
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillHideNotification, object: nil);
        super.viewWillDisappear(animated);
        DBChatStore.instance.storeMessage(draft: messageText, for: conversation.account, with: conversation.jid);
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        //NotificationCenter.default.removeObserver(self);
        super.viewDidDisappear(animated);
    }
    
    @objc func keyboardWillShow(_ notification: NSNotification) {
        if let userInfo = notification.userInfo {
            if let endRect = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
                guard endRect.height != 0 && endRect.size.width != 0 else {
                    return;
                }
                let window: UIView? = self.view.window;
                let keyboard = self.view.convert(endRect, from: window);
                let height = self.view.frame.size.height;
                let hasExternal = (keyboard.origin.y + keyboard.size.height) > height;
                
                let duration = userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as! TimeInterval;
                let curve = userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as! UInt;
                UIView.animate(withDuration: duration, delay: 0.0, options: [UIView.AnimationOptions(rawValue: curve), UIView.AnimationOptions.beginFromCurrentState], animations: {
                    if !hasExternal {
                        self.keyboardHeight = endRect.origin.y == 0 ? endRect.size.width : endRect.size.height;
                    } else {
                        self.keyboardHeight = height - keyboard.origin.y;
                    }
                    }, completion: nil);
            }
        }
    }
    
    @objc func keyboardWillHide(_ notification: NSNotification) {
        let curve = notification.userInfo![UIResponder.keyboardAnimationCurveUserInfoKey] as! UInt;
        UIView.animate(withDuration: notification.userInfo![UIResponder.keyboardAnimationDurationUserInfoKey] as! TimeInterval, delay: 0.0, options: [UIView.AnimationOptions(rawValue: curve), UIView.AnimationOptions.beginFromCurrentState], animations: {
            self.keyboardHeight = 0;
            }, completion: nil);
    }
    
    var keyboardHeight: CGFloat = 0 {
        didSet {
            self.view.constraints.first(where: { $0.firstAnchor == self.view.bottomAnchor || $0.secondAnchor == self.view.bottomAnchor })?.constant = keyboardHeight * -1;
        }
    }
    
    @IBAction func tableViewClicked(_ sender: AnyObject) {
        _ = self.chatViewInputBar.resignFirstResponder();
    }
        
    func startMessageCorrection(message: String, originId: String) {
        self.messageText = message;
        self.correctedMessageOriginId = originId;
    }
    
    func sendMessage() {
        assert(false, "This method should be overridden");
    }
    
    func sendAttachment(originalUrl: URL?, uploadedUrl: String, appendix: ChatAttachmentAppendix, completionHandler: (() -> Void)?) {
        assert(false, "This method should be overridden");
    }
    
    func messageTextCleared() {
        self.correctedMessageOriginId = nil;
    }
    
    @objc func sendMessageClicked(_ sender: Any) {
        self.sendMessage();
    }
    
}
