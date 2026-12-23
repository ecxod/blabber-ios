//
// ChatViewController.swift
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
import Shared
import Martin
import MartinOMEMO
import Combine

class ChatViewController : BaseChatViewControllerWithDataSourceAndContextMenuAndToolbar {

    var chat: Chat {
        return conversation as! Chat;
    }
    
    var titleView: ChatTitleView! {
        get {
            return (self.navigationItem.titleView as! ChatTitleView);
        }
    }
    
    private var cancellables: Set<AnyCancellable> = [];
    private var checkingOpenPGPSend = false;
    private var openPGPCheck = UUID();
    override func encryptionSelectionChanged() {
        openPGPCheck = UUID();
        checkingOpenPGPSend = false;
        sendMessageButton?.isEnabled = true;
        if selectedEncryption == .otr { showOTRSession() }
        else { OTRService.shared.end(account: chat.account, peer: chat.jid) }
        if [.openpgp, .openpgpLegacy].contains(selectedEncryption), let client = chat.context as? XMPPClient, client.isConnected {
            OpenPGPLegacyService.shared.prepare(client: client, jid: chat.jid)
        }
    }
    
    override func conversationTableViewDelegate() -> UITableViewDelegate? {
        return self;
    }
        
    override func viewDidLoad() {
        super.viewDidLoad()
        
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(ChatViewController.showBuddyInfo));
        self.titleView.isUserInteractionEnabled = true;
        self.titleView.addGestureRecognizer(recognizer);

        initializeSharing();
        NotificationCenter.default.publisher(for: OTRService.changed).receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self = self else { return }
            if let account = event.userInfo?["account"] as? BareJID, account != self.chat.account { return }
            if let peer = event.userInfo?["peer"] as? BareJID, peer != self.chat.jid { return }
            let state = OTRService.shared.snapshot(account: self.chat.account, peer: self.chat.jid)
            if self.selectedEncryption == .otr {
                self.refreshEncryptionControl()
                if self.viewIfLoaded?.window != nil { self.showComposerNotice(state.title) }
            } else if state.offered && self.viewIfLoaded?.window != nil {
                self.showComposerNotice(NSLocalizedString("This contact offers OTR. Select OTR to start a private session.", comment: "OTR offer"))
            }
        }.store(in: &lifetimeSubscriptions)
        NotificationCenter.default.publisher(for: Chat.openPGPUnavailable).receive(on: DispatchQueue.main).sink { [weak self] notification in
            guard let self = self,
                  self.viewIfLoaded?.window != nil,
                  self.selectedEncryption == .openpgp,
                  notification.userInfo?["account"] as? String == self.chat.account.stringValue,
                  notification.userInfo?["jid"] as? String == self.chat.jid.stringValue else { return };
            if (self.messageText?.isEmpty ?? true), let draft = notification.userInfo?["draft"] as? String {
                if let correction = notification.userInfo?["correction"] as? String { self.startMessageCorrection(message: draft, originId: correction) }
                else { self.messageText = draft };
            };
            self.openPGPIsUnavailable();
        }.store(in: &lifetimeSubscriptions);
    }
    private var lifetimeSubscriptions: Set<AnyCancellable> = [];
    private func openPGPIsUnavailable() {
        guard viewIfLoaded?.window != nil, !chat.isSelfChat, selectedEncryption == .openpgp else { return };
        selectEncryption(.none);
        showComposerNotice(NSLocalizedString("PGP is unavailable: this contact has no public key in PEP. You can import the public key manually. This chat is now set to Without encryption; the message has not been sent.", comment: ""));
    }
    
    @objc func showBuddyInfo(_ button: Any) {
        let navigation = storyboard?.instantiateViewController(withIdentifier: "ContactViewNavigationController") as! UINavigationController;
        let contactView = navigation.visibleViewController as! ContactViewController;
        contactView.account = conversation.account;
        contactView.jid = conversation.jid;
        contactView.chat = self.chat;
        //contactView.showEncryption = true;
        navigation.title = self.navigationItem.title;
        navigation.modalPresentationStyle = .formSheet;
        self.present(navigation, animated: true, completion: nil);

    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        
        installChatActionMenu()
        if [.openpgp, .openpgpLegacy].contains(selectedEncryption), let client = chat.context as? XMPPClient, client.isConnected {
            OpenPGPLegacyService.shared.prepare(client: client, jid: chat.jid)
        }

        conversation.context?.$state.map({ $0 == .connected() }).receive(on: DispatchQueue.main).assign(to: \.connected, on: self.titleView).store(in: &cancellables);
        conversation.displayNamePublisher.map({ $0 }).assign(to: \.name, on: self.titleView).store(in: &cancellables);
        let jid = JID(chat.jid);
        conversation.statusPublisher.combineLatest(conversation.descriptionPublisher, chat.optionsPublisher, conversation.context!.module(.blockingCommand).$blockedJids).receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] (show, description, options, blockedJids) in
            let isBlocked = (blockedJids?.contains(jid) ?? false || blockedJids?.contains(JID(jid.domain)) ?? false);
            self?.titleView.setStatus(show, description: description, encryption: options.encryption, isBlocked: isBlocked);
        }).store(in: &cancellables)        
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        //NotificationCenter.default.removeObserver(self);
        cancellables.removeAll();
        super.viewDidDisappear(animated);
    }
    
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
    func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard let item = dataSource.getItem(at: indexPath.row) else {
            return;
        }

        let alert = UIAlertController(title: NSLocalizedString("Details", comment: "alert title"), message: item.state.errorMessage ?? NSLocalizedString("Unknown error occurred", comment: "alert body"), preferredStyle: .alert);
        if item.state.isError && item.state.direction == .outgoing {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Delete failed message", comment: "delete local error bubble"), style: .destructive) { _ in DBChatHistoryStore.instance.remove(item: item) })
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Resend", comment: "button label"), style: .default, handler: {(action) in
            switch item.payload {
            case .message(let message, _):
                self.chat.sendMessage(text: message, correctedMessageOriginId: nil);
                DBChatHistoryStore.instance.remove(item: item);
            case .attachment(let url, let appendix):
                let oldLocalFile = DownloadStore.instance.url(for: "\(item.id)");
                self.chat.sendAttachment(url: url, appendix: appendix, originalUrl: oldLocalFile, completionHandler: {
                    DBChatHistoryStore.instance.remove(item: item);
                });
            default:
                break;
            }
        }));
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "button label"), style: .cancel, handler: nil));
        self.present(alert, animated: true, completion: nil);
    }
     
    override func canExecuteContext(action: BaseChatViewControllerWithDataSourceAndContextMenuAndToolbar.ContextAction, forItem item: ConversationEntry, at indexPath: IndexPath) -> Bool {
        switch action {
        case .retract:
            if item.options.encryption.value == .otr { return false }
            return item.state.direction == .outgoing && XmppService.instance.getClient(for: item.conversation.account)?.isConnected ?? false;
        case .report:
            return item.state.direction == .incoming && XmppService.instance.getClient(for: item.conversation.account)?.module(.blockingCommand).isReportingSupported ?? false;
        default:
            return super.canExecuteContext(action: action, forItem: item, at: indexPath);
        }
    }
    
    override func executeContext(action: BaseChatViewControllerWithDataSourceAndContextMenuAndToolbar.ContextAction, forItem item: ConversationEntry, at indexPath: IndexPath) {
        switch action {
        case .retract:
            guard item.state.direction == .outgoing else {
                return;
            }
            
            chat.retract(entry: item)
        default:
            super.executeContext(action: action, forItem: item, at: indexPath);
        }
    }
    
    override func additionalChatMenuActions() -> [ChatMenuAction] {
        guard CallManager.isAvailable else { return [] }
        if CallManager.instance?.hasActiveCall == true {
            return [ChatMenuAction(title: NSLocalizedString("Return to call", comment: "resume active call"), symbol: "phone.fill") { [weak self] in self?.audioCall() }]
        }
        guard !chat.isSelfChat else { return [] }
        return [
            ChatMenuAction(title: NSLocalizedString("Audio call", comment: ""), symbol: "phone.fill") { [weak self] in self?.audioCall() },
            ChatMenuAction(title: NSLocalizedString("Video call", comment: ""), symbol: "video.fill") { [weak self] in self?.videoCall() }
        ]
    }

    @objc func audioCall() {
        VideoCallController.call(jid: self.conversation.jid, from: self.conversation.account, media: [.audio], sender: self);
    }
    
    @objc func videoCall() {
        VideoCallController.call(jid: self.conversation.jid, from: self.conversation.account, media: [.audio, .video], sender: self);
    }
    
    @IBAction func sendClicked(_ sender: UIButton) {
        sendMessage();
    }
    
    override func sendMessage() {
        guard let text = messageText, !text.isEmpty else {
            return;
        }
        guard !checkingOpenPGPSend else { return };
        if selectedEncryption == .otr {
            let state = OTRService.shared.snapshot(account: chat.account, peer: chat.jid)
            guard correctedMessageOriginId == nil else {
                showComposerNotice(NSLocalizedString("OTR does not support authenticated message corrections.", comment: "OTR correction")); return
            }
            guard state.secure && state.verified else {
                showComposerNotice(NSLocalizedString("Start OTR and verify the peer's fingerprint before sending.", comment: "OTR send gate"))
                showOTRSession(); return
            }
        }
        if selectedEncryption == .openpgpLegacy && correctedMessageOriginId != nil {
            showComposerNotice(NSLocalizedString("Classic OpenPGP does not support authenticated message corrections.", comment: "legacy correction")); return
        }
        let correction = correctedMessageOriginId;
        let selectedMode = selectedEncryption
        if [.openpgp, .openpgpLegacy].contains(selectedMode), let client = chat.context as? XMPPClient, client.isConnected {
            let check = UUID(); openPGPCheck = check;
            checkingOpenPGPSend = true; sendMessageButton?.isEnabled = false;
            let ensure: (@escaping (Result<Void, Error>) -> Void) -> Void = { completion in
                if selectedMode == .openpgpLegacy { OpenPGPLegacyService.shared.ensurePublicKey(client: client, jid: self.chat.jid, completion: completion) }
                else { OpenPGPService.shared.ensurePublicKey(client: client, jid: self.chat.jid, completion: completion) }
            }
            ensure { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self, self.openPGPCheck == check else { return };
                    self.checkingOpenPGPSend = false; self.sendMessageButton?.isEnabled = true;
                    guard self.selectedEncryption == selectedMode else { return };
                    switch result {
                    case .success:
                        self.chat.sendMessage(text: text, correctedMessageOriginId: correction);
                        if self.messageText == text && self.correctedMessageOriginId == correction { self.messageText = nil };
                    case .failure(let error):
                        if OpenPGPKeyConflictPresenter.present(error, account: self.chat.account, from: self, retry: { [weak self] in self?.sendMessage() }) { return }
                        if selectedMode == .openpgp, let missing = error as? OpenPGPKeyStore.MissingPublicKey, missing.jid == self.chat.jid.stringValue { self.openPGPIsUnavailable() }
                        else { self.showComposerNotice(NSLocalizedString(error.localizedDescription, comment: "")) };
                    }
                };
            };
            return;
        };
        chat.sendMessage(text: text, correctedMessageOriginId: correction);
        if messageText == text && correctedMessageOriginId == correction { messageText = nil };
    }
    
    
    override func sendAttachment(originalUrl: URL?, uploadedUrl: String, appendix: ChatAttachmentAppendix, completionHandler: (() -> Void)?) {
        chat.sendAttachment(url: uploadedUrl, appendix: appendix, originalUrl: originalUrl, completionHandler: completionHandler);
    }
        
}

class ChatTitleView: BaseConversationTitleView {

    var encryption: ChatEncryption? = nil;
    
    var name: String? {
        get {
            return nameView.text;
        }
        set {
            nameView.text = newValue;
        }
    }
    
    var connected: Bool = false {
        didSet {
            guard oldValue != connected else {
                return;
            }
            refresh();
        }
    }
    
//    var status: Presence? {
//        didSet {
//            self.refresh();
//        }
//    }

    private var statusShow: Presence.Show? = nil;
    private var statusDescription: String? = nil;
    private var isBlocked: Bool = false;
    
    func setStatus(_ show: Presence.Show?, description: String?, encryption: ChatEncryption?, isBlocked: Bool) {
        statusShow = show;
        statusDescription = description;
        self.encryption = encryption;
        self.isBlocked = isBlocked;
        refresh();
    }
    
//    func reload(for account: BareJID, with jid: BareJID) {
//        if let rosterModule: RosterModule = XmppService.instance.getClient(for: account)?.modulesManager.getModule(RosterModule.ID) {
//            self.name = rosterModule.rosterStore.get(for: JID(jid))?.name ?? jid.stringValue;
//        } else {
//            self.name = jid.stringValue;
//        }
//        self.encryption = (DBChatStore.instance.getChat(for: account, with: jid) as? DBChat)?.options.encryption;
//    }
    
    fileprivate func refresh() {
        DispatchQueue.main.async {
            let encryption = self.encryption ?? Settings.messageEncryption;
            if self.connected {
                let statusIcon = NSTextAttachment();
                statusIcon.image = self.isBlocked ? UIImage(systemName: "hand.raised")?.withTintColor(UIColor.systemRed) : AvatarStatusView.getStatusImage(self.statusShow);
                let height = self.statusView.font.pointSize;
                statusIcon.bounds = CGRect(x: 0, y: -2, width: height, height: height);
                if self.isBlocked {
                    let statusText = NSMutableAttributedString(attachment: statusIcon);
                    statusText.append(NSAttributedString(string: NSLocalizedString("Blocked", comment: "user status - contact blocked")));
                    self.statusView.attributedText = statusText;
                } else {
                    var desc = self.statusDescription;
                    if desc == nil {
                        let show = self.statusShow;
                        if show == nil {
                            desc = NSLocalizedString("Offline", comment: "user status");
                        } else {
                            switch(show!) {
                            case .online:
                                desc = NSLocalizedString("Online", comment: "user status");
                            case .chat:
                                desc = NSLocalizedString("Free for chat", comment: "user status");
                            case .away:
                                desc = NSLocalizedString("Be right back", comment: "user status");
                            case .xa:
                                desc = NSLocalizedString("Away", comment: "user status");
                            case .dnd:
                                desc = NSLocalizedString("Do not disturb", comment: "user status");
                            }
                        }
                    }
                    let statusText = NSMutableAttributedString(string: encryption == .none ? "" : "\u{1F512} ");
                    statusText.append(NSAttributedString(attachment: statusIcon));
                    statusText.append(NSAttributedString(string: desc!));
                    self.statusView.attributedText = statusText;
                }
            } else {
                switch encryption {
                case .omemo, .openpgp, .openpgpLegacy, .otr:
                    self.statusView.text = "\u{1F512} \u{26A0} \(NSLocalizedString("Not connected", comment: "channel status label"))!";
                case .none:
                    self.statusView.text = "\u{26A0} \(NSLocalizedString("Not connected", comment: "channel status label"))!";
                }
            }            
        }
    }
}
