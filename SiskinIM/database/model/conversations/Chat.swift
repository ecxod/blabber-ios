//
// Chat.swift
//
// Siskin IM
// Copyright (C) 2021 "Tigase, Inc." <office@tigase.com>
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

import Foundation
import Martin
import MartinOMEMO
import UIKit
import Combine
import Shared
import Intents
import TigaseSQLite3

public class Chat: ConversationBaseWithOptions<ChatOptions>, ChatProtocol, Conversation {
    static let openPGPUnavailable = Notification.Name("BlabberChatOpenPGPUnavailable");
    
    public var isSelfChat: Bool { account == jid }
    @Published private var notesName = NSLocalizedString("Notes", comment: "self chat name");
    public override var displayName: String { isSelfChat ? notesName : super.displayName }
    public override var displayNamePublisher: Published<String>.Publisher { isSelfChat ? $notesName : super.displayNamePublisher }
    public override var notifications: ConversationNotification { isSelfChat ? .none : super.notifications }

    public override var defaultMessageType: StanzaType {
        return .chat;
    }
    
    var localChatState: ChatState = .active;
    @Published
    private(set) var remoteChatState: ChatState? = nil;
    
    public var automaticallyFetchPreviews: Bool {
        return isSelfChat || DBRosterStore.instance.item(for: account, jid: JID(jid)) != nil;
    }
    
    private var cancellables: Set<AnyCancellable> = [];
    
    public var debugDescription: String {
        return "Chat(account: \(account), jid: \(jid))";
    }

    init(dispatcher: QueueDispatcher, context: Context, jid: BareJID, id: Int, timestamp: Date, lastActivity: LastConversationActivity?, unread: Int, options: ChatOptions) {
        let contact = ContactManager.instance.contact(for: .init(account: context.userBareJid, jid: jid, type: .buddy));
        super.init(dispatcher: dispatcher, context: context, jid: jid, id: id, timestamp: timestamp, lastActivity: lastActivity, unread: unread, options: options, displayableId: contact);
        (context.module(.httpFileUpload) as! HttpFileUploadModule).isAvailablePublisher.combineLatest(context.$state, { isAvailable, state -> [ConversationFeature] in
            if case .connected(_) = state {
                return isAvailable ? [.httpFileUpload, .omemo, .openpgp] : [.omemo, .openpgp];
            } else {
                return [.omemo, .openpgp];
            }
        }).sink(receiveValue: { [weak self] value in
            self?.update(features: value);
        }).store(in: &cancellables);
    }
    
    public func isLocalParticipant(jid: JID) -> Bool {
        return account == jid.bareJid;
    }
    
    func changeChatState(state: ChatState) -> Message? {
        guard !isSelfChat, (options.encryption ?? Settings.messageEncryption) != .openpgp, localChatState != state else {
            return nil;
        }
        self.localChatState = state;
        if (remoteChatState != nil) {
            let msg = Message();
            msg.to = JID(jid);
            msg.type = StanzaType.chat;
            msg.chatState = state;
            return msg;
        }
        return nil;
    }
    
    private var remoteChatStateTimer: Foundation.Timer?;
    
//    func updateDisplayName(rosterItem: RosterItem?) {
//        DispatchQueue.main.async {
//            self.displayName = rosterItem?.name ?? self.jid.stringValue;
//        }
//    }
    
    func update(remoteChatState state: ChatState?) {
        // proper handle when we have the same state!!
        let prevState = remoteChatState;
        if prevState == .composing {
            remoteChatStateTimer?.invalidate();
            remoteChatStateTimer = nil;
        }
        self.remoteChatState = state;
        
        if state == .composing {
            DispatchQueue.main.async {
                self.remoteChatStateTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 60.0, repeats: false, block: { [weak self] timer in
                guard let that = self else {
                    return;
                }
                if that.remoteChatState == .composing {
                    that.remoteChatState = .active;
                    that.remoteChatStateTimer = nil;
                }
            });
            }
        }
    }
    
    public override func createMessage(text: String, id: String, type: StanzaType) -> Message {
        let msg = super.createMessage(text: text, id: id, type: type);
        msg.chatState = isSelfChat ? nil : .active;
        msg.isMarkable = !isSelfChat;
        msg.messageDelivery = isSelfChat ? nil : .request;
        self.localChatState = .active;
        return msg;
    }
    
    public func canSendChatMarker() -> Bool {
        return !isSelfChat;
    }
    
    public func sendChatMarker(_ marker: Message.ChatMarkers, andDeliveryReceipt receipt: Bool) {
        guard (options.encryption ?? Settings.messageEncryption) != .otr else { return }
        guard !isSelfChat, Settings.confirmMessages && options.confirmMessages else {
            return;
        }
        
        let message = self.createMessage();
        message.chatMarkers = marker;
        if receipt {
            message.messageDelivery = .received(id: marker.id)
        }
        message.hints = [.store];
        self.send(message: message, completionHandler: nil);
    }
 
    public func prepareAttachment(url originalURL: URL, completionHandler: @escaping (Result<(URL, Bool, ((URL) -> URL)?), ShareError>) -> Void) {
        guard originalURL.isFileURL else {
            completionHandler(.failure(.noAccessError));
            return;
        }
        let encryption = self.options.encryption ?? Settings.messageEncryption;
        switch encryption {
        case .otr:
            completionHandler(.failure(.unknownError)); return
        case .none:
            completionHandler(.success((originalURL, false, nil)));
        case .omemo, .openpgp, .openpgpLegacy:
            guard let omemoModule: OMEMOModule = self.context?.module(.omemo), let data = try? Data(contentsOf: originalURL) else {
                completionHandler(.failure(.unknownError));
                return;
            }
            let result = omemoModule.encryptFile(data: data);
            switch result {
            case .success(let (encryptedData, hash)):
                let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);
                do {
                    try encryptedData.write(to: tmpFile);
                    completionHandler(.success((tmpFile, true, { url in
                        var parts = URLComponents(url: url, resolvingAgainstBaseURL: true)!;
                        parts.scheme = "aesgcm";
                        parts.fragment = hash;
                        let shareUrl = parts.url!;

                        return shareUrl;
                    })));
                } catch {
                    completionHandler(.failure(.noAccessError));
                }
            case .failure(_):
                completionHandler(.failure(.unknownError));
            }
        }
    }
    
    public func sendMessage(text: String, correctedMessageOriginId: String?) {
        let stanzaId = UUID().uuidString;
        let encryption = self.options.encryption ?? Settings.messageEncryption;
        if encryption == .otr && (isSelfChat || correctedMessageOriginId != nil) { return }
        
        if let correctedMessageId = correctedMessageOriginId {
            guard let id = DBChatHistoryStore.instance.findItemId(for: self, originId: correctedMessageId, sender: .none) else { return };
            let marker: ConversationEntryEncryption;
            switch encryption {
            case .otr: return
            case .none: marker = .none;
            case .openpgpLegacy: marker = .decrypted(fingerprint: "pgp27:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
            case .openpgp: marker = .decrypted(fingerprint: "ox:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
            case .omemo:
                guard let device = DBOMEMOStore.instance.localRegistrationId(forAccount: account) else { return };
                marker = .decrypted(fingerprint: DBOMEMOStore.instance.identityFingerprint(forAccount: account, andAddress: SignalAddress(name: account.stringValue, deviceId: Int32(bitPattern: device))));
            };
            do {
                // Retry a correction with the cipher actually chosen beside the
                // composer, including an explicit switch to no encryption.
                try Database.main.writer { database in
                    try database.update("UPDATE chat_history SET encryption=?,fingerprint=? WHERE id=?", params: [marker.value.rawValue, marker.fingerprint, id]);
                };
            } catch { return };
            DBChatHistoryStore.instance.correctMessage(for: self, stanzaId: correctedMessageId, sender: .none, data: text, correctionStanzaId: stanzaId, correctionTimestamp: Date(), newState: .outgoing(.unsent));
        } else {
            var messageEncryption: ConversationEntryEncryption = .none;
            switch encryption {
            case .otr:
                let peer = OTRService.shared.snapshot(account: account, peer: jid).peerFingerprint ?? "pending"
                messageEncryption = .decrypted(fingerprint: "otr:" + peer)
            case .omemo:
                messageEncryption = .decrypted(fingerprint: DBOMEMOStore.instance.identityFingerprint(forAccount: self.account, andAddress: SignalAddress(name: self.account.stringValue, deviceId: Int32(bitPattern: DBOMEMOStore.instance.localRegistrationId(forAccount: self.account)!))));
            case .openpgpLegacy:
                messageEncryption = .decrypted(fingerprint: "pgp27:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
            case .openpgp:
                messageEncryption = .decrypted(fingerprint: "ox:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
            case .none:
                break;
            }
            let options = ConversationEntry.Options(recipient: .none, encryption: messageEncryption, isMarkable: true)
            DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.unsent), sender: .me(conversation: self), type: .message, timestamp: Date(), stanzaId: stanzaId, serverMsgId: nil, remoteMsgId: nil, data: text, appendix: nil, options: options, linkPreviewAction: .none, completionHandler: nil);
        }
        
        resendMessage(content: text, isAttachment: false, encryption: encryption, stanzaId: stanzaId, correctedMessageOriginId: correctedMessageOriginId);
    }
    
    // we are only encrypting URL and not file content, it should be encoded prior uploading
    public func sendAttachment(url: String, appendix: ChatAttachmentAppendix, originalUrl: URL?, completionHandler: (()->Void)?) {
        let stanzaId = UUID().uuidString;
        let encryption = appendix.preparedEncryption ?? self.options.encryption ?? Settings.messageEncryption;
        guard encryption != .otr else { completionHandler?(); return }

        var messageEncryption: ConversationEntryEncryption = .none;
        switch encryption {
        case .otr: return
        case .omemo:
            messageEncryption = .decrypted(fingerprint: DBOMEMOStore.instance.identityFingerprint(forAccount: self.account, andAddress: SignalAddress(name: self.account.stringValue, deviceId: Int32(bitPattern: DBOMEMOStore.instance.localRegistrationId(forAccount: self.account)!))));
        case .openpgpLegacy:
            messageEncryption = .decrypted(fingerprint: "pgp27:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
        case .openpgp:
            messageEncryption = .decrypted(fingerprint: "ox:" + (OpenPGPKeyStore.shared.active(account: account.stringValue) ?? "pending"));
        case .none:
            break;
        }
        let options = ConversationEntry.Options(recipient: .none, encryption: messageEncryption, isMarkable: true)
        DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.unsent), sender: .me(conversation: self), type: .attachment, timestamp: Date(), stanzaId: stanzaId, serverMsgId: nil, remoteMsgId: nil, data: url, appendix: appendix, options: options, linkPreviewAction: .none, completionHandler: { msgId in
            if let url = originalUrl {
                _ = DownloadStore.instance.store(url, filename:  appendix.filename ?? url.lastPathComponent, with: "\(msgId)");
            }
            completionHandler?();
        });
        resendMessage(content: url, isAttachment: true, encryption: encryption, stanzaId: stanzaId, correctedMessageOriginId: nil);
    }
    
    func resendMessage(content: String, isAttachment: Bool, encryption: ChatEncryption, stanzaId: String, correctedMessageOriginId: String?) {
        let message = createMessage(text: content, id: stanzaId);
        if isAttachment {
            message.oob = content
        }
        message.lastMessageCorrectionId = correctedMessageOriginId;
        
        if #available(iOS 15.0, *), !isSelfChat {
            let sender = INPerson(personHandle: INPersonHandle(value: account.stringValue, type: .unknown), nameComponents: nil, displayName: AccountManager.getAccount(for: self.account)?.nickname, image: AvatarManager.instance.avatar(for: self.account, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: account.stringValue, isMe: true, suggestionType: .instantMessageAddress);
            let recipient = INPerson(personHandle: INPersonHandle(value: jid.stringValue, type: .unknown), nameComponents: nil, displayName: self.displayName, image: AvatarManager.instance.avatar(for: self.jid, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
            let intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: nil, conversationIdentifier: "account=\(account.stringValue)|sender=\(jid.stringValue)", serviceName: "Blabber", sender: sender, attachments: nil);
            let interaction = INInteraction(intent: intent, response: nil);
            interaction.direction = .outgoing;
            interaction.donate(completion: nil);
        }
        
        send(message: message, encryption: encryption, completionHandler: { result in
            switch result {
            case .success(_):
                DBChatHistoryStore.instance.updateItemState(for: self, stanzaId: correctedMessageOriginId ?? message.id!, from: .outgoing(.unsent), to: .outgoing(.sent), withTimestamp: correctedMessageOriginId != nil ? nil : Date());
            case .failure(let error):
                switch error {
                case .gone:
                    return;
                default:
                    break;
                }
                if [.openpgp, .openpgpLegacy].contains(encryption), !isAttachment, correctedMessageOriginId == nil, error.errorCondition == .unexpected_request {
                    TransientSendFailure.report(account: self.account, jid: self.jid, text: content, error: error) {
                        if let id = DBChatHistoryStore.instance.findItemId(for: self, originId: stanzaId, sender: .none),
                           let item = DBChatHistoryStore.instance.message(for: self, withId: id) {
                            if case .outgoing(.unsent) = item.state { DBChatHistoryStore.instance.remove(item: item) }
                        }
                    }
                    return
                }
                DBChatHistoryStore.instance.markOutgoingAsError(for: self, stanzaId: message.id!, errorCondition: .undefined_condition, errorMessage: error.message)
            }
        })
    }
    
    private func send(message: Message, encryption: ChatEncryption, completionHandler: @escaping (Result<Void,XMPPError>)->Void) {
        XmppService.instance.tasksQueue.schedule(for: jid, task: { callback in
            switch encryption {
            case .otr:
                OTRService.shared.send(message, account: self.account, peer: self.jid) { result in completionHandler(result); callback() }
            case .openpgpLegacy:
                guard let client = self.context as? XMPPClient, client.isConnected else { completionHandler(.failure(.gone(nil))); callback(); return }
                OpenPGPLegacyService.shared.encrypt(message: message, client: client, recipients: [self.jid]) { result in
                    switch result {
                    case .success(let sealed): super.send(message: sealed) { result in completionHandler(result); callback() }
                    case .failure(let error):
                        if message.oob != nil { OpenPGPKeyConflictPresenter.presentIfVisible(error, account: self.account) }
                        completionHandler(.failure(.unexpected_request(error.localizedDescription))); callback()
                    }
                }
            case .openpgp:
                guard let client = self.context as? XMPPClient, client.isConnected else {
                    completionHandler(.failure(.gone(nil))); callback(); return;
                };
                OpenPGPService.shared.encrypt(message: message, client: client, recipients: [self.jid]) { result in
                    switch result {
                    case .success(let sealed):
                        super.send(message: sealed, completionHandler: { result in completionHandler(result); callback() });
                    case .failure(let error):
                        if message.oob != nil { OpenPGPKeyConflictPresenter.presentIfVisible(error, account: self.account) }
                        if let missing = error as? OpenPGPKeyStore.MissingPublicKey, missing.jid == self.jid.stringValue {
                            var info: [String: Any] = ["account": self.account.stringValue, "jid": self.jid.stringValue];
                            if message.oob == nil, let draft = message.body { info["draft"] = draft; info["correction"] = message.lastMessageCorrectionId };
                            NotificationCenter.default.post(name: Chat.openPGPUnavailable, object: nil, userInfo: info);
                        };
                        completionHandler(.failure(.unexpected_request(error.localizedDescription))); callback();
                    }
                };
            case .none:
                super.send(message: message, completionHandler: { result in
                    completionHandler(result);
                    callback();
                });
            case .omemo:
                guard let context = self.context as? XMPPClient, context.isConnected else {
                    completionHandler(.failure(.gone(nil)));
                    callback();
                    return;
                }
                message.oob = nil;
                OMEMOMessageEncryption.encode(message: message, context: context, recipients: [self.jid], completionHandler: { result in
                    switch result {
                    case .successMessage(let encodedMessage, _):
                        guard context.isConnected else {
                            completionHandler(.failure(.gone(nil)))
                            callback();
                            return;
                        }
                        super.send(message: encodedMessage, completionHandler: { result in
                            completionHandler(result);
                            callback();
                        });
                    case .failure(let error):
                        var errorMessage = NSLocalizedString("It was not possible to send encrypted message due to encryption error", comment: "message encryption failure");
                        switch error {
                        case .noSession:
                            errorMessage = NSLocalizedString("There is no trusted device to send message to", comment: "message encryption failure");
                        default:
                            break;
                        }
                        completionHandler(.failure(.unexpected_request(errorMessage)));
                        callback();
                    }
                })
            }
        })
    }

    public override func isLocal(sender: ConversationEntrySender) -> Bool {
        switch sender {
        case .me(_):
            return true;
        default:
            return false;
        }
    }
}

typealias ConversationOptionsProtocol = ChatOptionsProtocol

public struct ChatOptions: Codable, ConversationOptionsProtocol, Equatable {
    
    var encryption: ChatEncryption?;
    public var notifications: ConversationNotification = .always;
    public var confirmMessages: Bool = true;
    
    init() {}
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self);
        if let val = try container.decodeIfPresent(String.self, forKey: .encryption) {
            encryption = ChatEncryption(rawValue: val);
        }
        notifications = ConversationNotification(rawValue: try container.decodeIfPresent(String.self, forKey: .notifications) ?? "") ?? .always;
        confirmMessages = try container.decodeIfPresent(Bool.self, forKey: .confirmMessages) ?? true;
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self);
        if encryption != nil {
            try container.encode(encryption!.rawValue, forKey: .encryption);
        }
        if notifications != .always {
            try container.encode(notifications.rawValue, forKey: .notifications);
        }
        try container.encode(confirmMessages, forKey: .confirmMessages);
    }
    
    public func equals(_ options: ChatOptionsProtocol) -> Bool {
        guard let options = options as? ChatOptions else {
            return false;
        }
        return options == self;
    }
    
    enum CodingKeys: String, CodingKey {
        case encryption = "encrypt"
        case notifications = "notifications";
        case confirmMessages = "confirmMessages"
    }
}
