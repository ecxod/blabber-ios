//
// Room.swift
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

public class Room: ConversationBaseWithOptions<RoomOptions>, RoomProtocol, Conversation, RoomWithPushSupportProtocol {
        
    open override var defaultMessageType: StanzaType {
        return .groupchat;
    }

    private let occupantsStore = RoomOccupantsStoreBase();
    
    public var occupantsPublisher: AnyPublisher<[MucOccupant], Never> {
        return occupantsStore.occupantsPublisher;
    }
    
    private let displayable: RoomDisplayableId;
    @Published
    public var role: MucRole = .none;
    @Published
    public var affiliation: MucAffiliation = .none;
    
    @Published
    public private(set) var state: RoomState = .not_joined() {
        didSet {
            switch state {
            case .joined:
                DispatchQueue.main.async {
                    self.displayable.status = .online;
                }
            case .requested:
                DispatchQueue.main.async {
                    self.displayable.status = .away;
                }
            default:
                DispatchQueue.main.async {
                    self.displayable.status = nil;
                }
            }
        }
    }
    public var statePublisher: AnyPublisher<RoomState, Never> {
        return $state.eraseToAnyPublisher();
    }
    
    public var subject: String? {
        get {
            return displayable.description;
        }
        set {
            DispatchQueue.main.async {
                self.displayable.description = newValue;
            }
        }
    }
    
    public var name: String? {
        return options.name;
    }
    
    public var nickname: String {
        return options.nickname;
    }
    
    public var password: String? {
        return options.password;
    }
    
    public var automaticallyFetchPreviews: Bool {
        return true;
    }
    
    public var roomJid: BareJID {
        return jid;
    }

    public var debugDescription: String {
        return "Room(account: \(account), jid: \(jid))";
    }
    
    @Published
    public var roomFeatures: Set<Feature> = [] {
        didSet {
            if roomFeatures.contains(.membersOnly) && roomFeatures.contains(.nonAnonymous) {
                refreshEncryptionMembers()
            } else { membershipSnapshot.invalidate() }
        }
    }

    public enum Feature: String {
        case membersOnly = "muc_membersonly"
        case nonAnonymous = "muc_nonanonymous"
        case moderated = "muc_moderated"
        case messageModeration = "urn:xmpp:message-moderate:0"
    }
    
    private var cancellables: Set<AnyCancellable> = [];
    
    init(dispatcher: QueueDispatcher,context: Context, jid: BareJID, id: Int, timestamp: Date, lastActivity: LastChatActivity?, unread: Int, options: RoomOptions) {
        self.displayable = RoomDisplayableId(displayName: options.name ?? jid.stringValue, status: nil, avatar: AvatarManager.instance.avatarPublisher(for: .init(account: context.userBareJid, jid: jid, mucNickname: nil)), description: nil);
        super.init(dispatcher: dispatcher, context: context, jid: jid, id: id, timestamp: timestamp, lastActivity: lastActivity, unread: unread, options: options, displayableId: displayable);
        (context.module(.httpFileUpload) as! HttpFileUploadModule).isAvailablePublisher.combineLatest(self.statePublisher, self.$roomFeatures, { isAvailable, state, roomFeatures -> [ConversationFeature] in
            var features: [ConversationFeature] = [];
            if state == .joined {
                if isAvailable {
                    features.append(.httpFileUpload);
                }
                if roomFeatures.contains(.membersOnly) && roomFeatures.contains(.nonAnonymous) {
                    features.append(.omemo);
                    features.append(.openpgp);
                }
            }
            return features;
        }).sink(receiveValue: { [weak self] value in self?.update(features: value); }).store(in: &cancellables);
    }

    public override func isLocal(sender: ConversationEntrySender) -> Bool {
        switch sender {
        case .occupant(let nickname, let jid):
            guard let jid = jid else {
                return nickname == self.nickname;
            }
            return jid == account;
        default:
            return false;
        }
    }
    
    private static let nonMembersAffiliations: Set<MucAffiliation> = [.none, .outcast];
    private let membershipSnapshot = MucMembershipSnapshot()
    private var membershipRefresh: DispatchWorkItem?
    private var membershipObservers: [ObjectIdentifier: AnyCancellable] = [:]
    public var members: [JID]? { membershipSnapshot.values?.map { JID($0) } }

    func refreshEncryptionMembers(completion: @escaping (Result<[BareJID], Error>) -> Void = { _ in }) {
        let request = membershipSnapshot.invalidate()
        guard roomFeatures.contains(.membersOnly), roomFeatures.contains(.nonAnonymous),
              let muc = context?.module(.muc) else {
            completion(.failure(OpenPGPCrypto.Failure(NSLocalizedString("Encrypted group membership is unavailable.", comment: "MUC membership")))); return
        }
        let affiliations: [MucAffiliation] = [.member, .admin, .owner]
        func fetch(_ index: Int, _ lists: [[String]]) {
            guard index < affiliations.count else {
                guard self.membershipSnapshot.commit(request, lists: lists, account: self.account.stringValue),
                      let members = self.membershipSnapshot.values else {
                    completion(.failure(OpenPGPCrypto.Failure(NSLocalizedString("The server did not return a complete room member list.", comment: "MUC membership")))); return
                }
                completion(.success(members.map { BareJID($0) })); return
            }
            muc.getRoomAffiliations(from: self, with: affiliations[index]) { result in
                switch result {
                case .success(let entries): fetch(index + 1, lists + [entries.map { $0.jid.bareJid.stringValue }])
                case .failure(let error): completion(.failure(error))
                }
            }
        }
        fetch(0, [])
    }

    private func scheduleMembershipRefresh() {
        guard roomFeatures.contains(.membersOnly), roomFeatures.contains(.nonAnonymous) else { return }
        membershipSnapshot.invalidate()
        dispatcher.async { [weak self] in
            guard let self = self else { return }
            self.membershipRefresh?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refreshEncryptionMembers() }
            self.membershipRefresh = work
            self.dispatcher.queue.asyncAfter(deadline: .now() + 0.2, execute: work)
        }
    }

    public var occupants: [MucOccupant] {
        return dispatcher.sync {
            return self.occupantsStore.occupants;
        }
    }
    
    public func occupant(nickname: String) -> MucOccupant? {
        return dispatcher.sync {
            return occupantsStore.occupant(nickname: nickname);
        }
    }
    
    public func addOccupant(nickname: String, presence: Presence) -> MucOccupant {
        let occupant = MucOccupant(nickname: nickname, presence: presence, for: self);
        dispatcher.async(flags: .barrier) {
            self.occupantsStore.add(occupant: occupant);
            self.membershipObservers[ObjectIdentifier(occupant)] = occupant.$presence.map { presence in
                let item = presence.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user")?.findChild(name: "item")
                return (item?.getAttribute("affiliation") ?? "none") + "|" + (item?.getAttribute("jid") ?? "")
            }.removeDuplicates().dropFirst().sink { [weak self] _ in self?.scheduleMembershipRefresh() }
            self.scheduleMembershipRefresh()
        }
        return occupant;
    }
    
    public func remove(occupant: MucOccupant) {
        dispatcher.async(flags: .barrier) {
            self.occupantsStore.remove(occupant: occupant);
            self.membershipObservers.removeValue(forKey: ObjectIdentifier(occupant))
            // A departure is not a revoked membership. Re-read all affiliations
            // so offline members remain recipients and banned users are removed.
            self.scheduleMembershipRefresh()
        }
    }

    public func addTemp(nickname: String, occupant: MucOccupant) {
        dispatcher.async(flags: .barrier) {
            self.occupantsStore.addTemp(nickname: nickname, occupant: occupant);
        }
    }
    
    public func removeTemp(nickname: String) -> MucOccupant? {
        return dispatcher.sync(flags: .barrier) {
            return occupantsStore.removeTemp(nickname: nickname);
        }
    }
    
    public func updateRoom(name: String?) {
        updateOptions({ options in
            options.name = name;
        });
    }
    
    public override func updateOptions(_ fn: @escaping (inout RoomOptions) -> Void, completionHandler: (()->Void)? = nil) {
        super.updateOptions(fn, completionHandler: completionHandler);
        DispatchQueue.main.async {
            self.displayable.displayName = self.options.name ?? self.jid.stringValue;
        }
    }
    
    public func update(state: RoomState) {
        dispatcher.async(flags: .barrier) {
            self.state = state;
            if state != .joined && state != .requested {
                self.occupantsStore.removeAll();
                self.membershipSnapshot.invalidate()
                self.membershipRefresh?.cancel()
                self.membershipObservers.removeAll()
            }
        }
    }
        
    public override func createMessage(text: String, id: String, type: StanzaType) -> Message {
        let msg = super.createMessage(text: text, id: id, type: type);
        msg.isMarkable = true;
        if type == .groupchat {
            let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"));
            for nickname in GroupMention.nicknames(in: text, knownNicknames: occupants.map({ $0.nickname })) {
                guard let encoded = nickname.addingPercentEncoding(withAllowedCharacters: allowed) else { continue };
                msg.addChild(Element(name: "reference", attributes: ["xmlns": "urn:xmpp:reference:0",
                    "type": "mention", "uri": "xmpp:\(jid.stringValue)/\(encoded)"]));
            }
        }
        return msg;
    }
    
    public func sendMessage(text: String, correctedMessageOriginId: String?) {
        let encryption = self.options.encryption ?? (self.features.contains(.omemo) ? Settings.messageEncryption : .none);
        
        let message = self.createMessage(text: text);
        message.lastMessageCorrectionId = correctedMessageOriginId;
        
        guard encryption != .otr else { return }
        if encryption == .openpgp || encryption == .openpgpLegacy {
            sendOpenPGP(message: message, text: text, correction: correctedMessageOriginId, attachment: nil, original: nil, completion: nil, legacy: encryption == .openpgpLegacy);
            return;
        };
        if encryption == .omemo {
            guard features.contains(.omemo), let omemoModule = context?.modulesManager.module(.omemo) else { return };
            guard let members = self.members else {
                omemoFailure(OpenPGPCrypto.Failure(NSLocalizedString("Group membership is being refreshed. The message has not been sent. Please retry.", comment: "MUC membership refresh")), message: message, data: text, attachment: nil, original: nil)
                refreshEncryptionMembers()
                return
            }
            OMEMOMessageEncryption.encode(message: message, context: omemoModule.context!, recipients: members.map({ $0.bareJid }), completionHandler: { result in
                switch result {
                case .failure(let error):
                    self.omemoFailure(error, message: message, data: text, attachment: nil, original: nil);
                case .successMessage(let message, let fingerprint):
                    guard self.membershipSnapshot.matches(members.map { $0.bareJid.stringValue }) else {
                        self.omemoFailure(OpenPGPCrypto.Failure(NSLocalizedString("Group membership changed during encryption. The message has not been sent. Please retry.", comment: "MUC membership race")), message: message, data: text, attachment: nil, original: nil)
                        return
                    }
                    super.send(message: message, completionHandler: nil);
                    if #available(iOS 15.0, *) {
                        let sender = INPerson(personHandle: INPersonHandle(value: self.account.stringValue, type: .unknown), nameComponents: nil, displayName: self.nickname, image: AvatarManager.instance.avatar(for: self.account, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.account.stringValue, isMe: true, suggestionType: .instantMessageAddress);
                        let recipient = INPerson(personHandle: INPersonHandle(value: self.jid.stringValue, type: .unknown), nameComponents: nil, displayName: self.displayName, image: AvatarManager.instance.avatar(for: self.jid, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                        let intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: INSpeakableString(spokenPhrase: self.displayName), conversationIdentifier: "account=\(self.account.stringValue)|sender=\(self.jid.stringValue)", serviceName: "Blabber", sender: sender, attachments: nil);
                        let interaction = INInteraction(intent: intent, response: nil);
                        interaction.direction = .outgoing;
                        interaction.donate(completion: nil);
                    }
                    if correctedMessageOriginId == nil {
                        DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.sent), sender: .occupant(nickname: self.nickname, jid: nil), type: .message, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: text, options: .init(recipient: .none, encryption: .decrypted(fingerprint: fingerprint), isMarkable: true), linkPreviewAction: .auto, completionHandler: nil);
                    }
                }
            });
        } else {
            super.send(message: message, completionHandler: nil);
            if #available(iOS 15.0, *) {
                let sender = INPerson(personHandle: INPersonHandle(value: self.account.stringValue, type: .unknown), nameComponents: nil, displayName: self.nickname, image: AvatarManager.instance.avatar(for: self.account, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.account.stringValue, isMe: true, suggestionType: .instantMessageAddress);
                let recipient = INPerson(personHandle: INPersonHandle(value: self.jid.stringValue, type: .unknown), nameComponents: nil, displayName: self.displayName, image: AvatarManager.instance.avatar(for: self.jid, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                let intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: INSpeakableString(spokenPhrase: self.displayName), conversationIdentifier: "account=\(self.account.stringValue)|sender=\(self.jid.stringValue)", serviceName: "Blabber", sender: sender, attachments: nil);
                let interaction = INInteraction(intent: intent, response: nil);
                interaction.direction = .outgoing;
                interaction.donate(completion: nil);
            }
            if correctedMessageOriginId == nil {
                DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.sent), sender: .occupant(nickname: self.nickname, jid: nil), type: .message, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: text, options: .init(recipient: .none, encryption: .none, isMarkable: true), linkPreviewAction: .auto, completionHandler: nil);
            }
        }
    }
    
    public func prepareAttachment(url originalURL: URL, completionHandler: @escaping (Result<(URL, Bool, ((URL) -> URL)?), ShareError>) -> Void) {
        guard originalURL.isFileURL else {
            completionHandler(.failure(.noAccessError));
            return;
        }
        let encryption = self.options.encryption ?? (self.features.contains(.omemo) ? Settings.messageEncryption : .none);
        switch encryption {
        case .otr: completionHandler(.failure(.unknownError)); return
        case .none:
            completionHandler(.success((originalURL, false, nil)));
        case .omemo, .openpgp, .openpgpLegacy:
            guard features.contains(.omemo), let omemoModule: OMEMOModule = self.context?.module(.omemo), let data = try? Data(contentsOf: originalURL) else {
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
    
    public func sendAttachment(url uploadedUrl: String, appendix: ChatAttachmentAppendix, originalUrl: URL?, completionHandler: (() -> Void)?) {
        guard ((self.context as? XMPPClient)?.state ?? .disconnected()) == .connected(), self.state == .joined else {
            completionHandler?();
            return;
        }
        
        let encryption = appendix.preparedEncryption ?? self.options.encryption ?? (self.features.contains(.omemo) ? Settings.messageEncryption : .none);
        guard encryption != .otr else { completionHandler?(); return }
        
        let message = self.createMessage(text: uploadedUrl);
        if encryption == .openpgp || encryption == .openpgpLegacy {
            message.oob = uploadedUrl;
            sendOpenPGP(message: message, text: uploadedUrl, correction: nil, attachment: appendix, original: originalUrl, completion: completionHandler, legacy: encryption == .openpgpLegacy);
            return;
        };
        if encryption == .omemo {
            guard features.contains(.omemo), let omemoModule = context?.modulesManager.module(.omemo) else {
                completionHandler?();
                return;
            };
            guard let members = self.members else {
                omemoFailure(OpenPGPCrypto.Failure(NSLocalizedString("Group membership is being refreshed. The message has not been sent. Please retry.", comment: "MUC membership refresh")), message: message, data: uploadedUrl, attachment: appendix, original: originalUrl)
                refreshEncryptionMembers()
                completionHandler?()
                return
            }
            OMEMOMessageEncryption.encode(message: message, context: omemoModule.context!, recipients: members.map({ $0.bareJid }), completionHandler: { result in
                switch result {
                case .failure(let error):
                    self.omemoFailure(error, message: message, data: uploadedUrl, attachment: appendix, original: originalUrl);
                case .successMessage(let message, let fingerprint):
                    guard self.membershipSnapshot.matches(members.map { $0.bareJid.stringValue }) else {
                        self.omemoFailure(OpenPGPCrypto.Failure(NSLocalizedString("Group membership changed during encryption. The message has not been sent. Please retry.", comment: "MUC membership race")), message: message, data: uploadedUrl, attachment: appendix, original: originalUrl)
                        completionHandler?()
                        return
                    }
                    super.send(message: message, completionHandler: nil);
                    if #available(iOS 15.0, *) {
                        let sender = INPerson(personHandle: INPersonHandle(value: self.account.stringValue, type: .unknown), nameComponents: nil, displayName: self.nickname, image: AvatarManager.instance.avatar(for: self.account, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.account.stringValue, isMe: true, suggestionType: .instantMessageAddress);
                        let recipient = INPerson(personHandle: INPersonHandle(value: self.jid.stringValue, type: .unknown), nameComponents: nil, displayName: self.displayName, image: AvatarManager.instance.avatar(for: self.jid, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                        let intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: INSpeakableString(spokenPhrase: self.displayName), conversationIdentifier: "account=\(self.account.stringValue)|sender=\(self.jid.stringValue)", serviceName: "Blabber", sender: sender, attachments: nil);
                        let interaction = INInteraction(intent: intent, response: nil);
                        interaction.direction = .outgoing;
                        interaction.donate(completion: nil);
                    }
                    DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.sent), sender: .occupant(nickname: self.nickname, jid: nil), type: .attachment, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: uploadedUrl, appendix: appendix, options: .init(recipient: .none, encryption: .decrypted(fingerprint: fingerprint), isMarkable: true), linkPreviewAction: .auto, completionHandler: { msgId in
                        if let url = originalUrl {
                            _ = DownloadStore.instance.store(url, filename: appendix.filename ?? url.lastPathComponent, with: "\(msgId)");
                        }
                    });
                }
                completionHandler?();
            });
        } else {
            message.oob = uploadedUrl;
            super.send(message: message, completionHandler: nil);
            if #available(iOS 15.0, *) {
                let sender = INPerson(personHandle: INPersonHandle(value: self.account.stringValue, type: .unknown), nameComponents: nil, displayName: self.nickname, image: AvatarManager.instance.avatar(for: self.account, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.account.stringValue, isMe: true, suggestionType: .instantMessageAddress);
                let recipient = INPerson(personHandle: INPersonHandle(value: self.jid.stringValue, type: .unknown), nameComponents: nil, displayName: self.displayName, image: AvatarManager.instance.avatar(for: self.jid, on: self.account)?.inImage(), contactIdentifier: nil, customIdentifier: self.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                let intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: INSpeakableString(spokenPhrase: self.displayName), conversationIdentifier: "account=\(self.account.stringValue)|sender=\(self.jid.stringValue)", serviceName: "Blabber", sender: sender, attachments: nil);
                let interaction = INInteraction(intent: intent, response: nil);
                interaction.direction = .outgoing;
                interaction.donate(completion: nil);
            }
            DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.sent), sender: .occupant(nickname: self.nickname, jid: nil), type: .attachment, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: uploadedUrl, appendix: appendix, options: .init(recipient: .none, encryption: .none, isMarkable: true), linkPreviewAction: .auto, completionHandler: { msgId in
                if let url = originalUrl {
                    _ = DownloadStore.instance.store(url, filename: appendix.filename ?? url.lastPathComponent, with: "\(msgId)");
                }
            });
        }
    }
    
    private func omemoFailure(_ error: Error, message: Message, data: String, attachment: ChatAttachmentAppendix?, original: URL?) {
        let explanation = error is OpenPGPCrypto.Failure ? error.localizedDescription : NSLocalizedString("OMEMO could not encrypt for every selected device. The message has not been sent.", comment: "OMEMO send failure")
        // Retain failed group messages and attachments, rather than silently
        // dropping the user's text when a device bundle is unavailable.
        DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing_error(.displayed, errorMessage: explanation), sender: .occupant(nickname: self.nickname, jid: nil), type: attachment == nil ? .message : .attachment, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: data, appendix: attachment, options: .init(recipient: .none, encryption: .none, isMarkable: false), linkPreviewAction: .none, completionHandler: { id in
            if let original = original { _ = DownloadStore.instance.store(original, filename: attachment?.filename ?? original.lastPathComponent, with: "\(id)") }
        })
        openPGPFailure(OpenPGPCrypto.Failure(explanation), title: "OMEMO")
    }

    private func sendOpenPGP(message: Message, text: String, correction: String?, attachment: ChatAttachmentAppendix?, original: URL?, completion: (() -> Void)?, legacy: Bool = false) {
        func failed(_ error: Error) {
            if attachment == nil {
                TransientSendFailure.report(account: self.account, jid: self.jid, text: text, error: error)
                completion?()
                return
            }
            // A missing member key must not discard the text already cleared
            // from the composer. Retain the intended cipher and any attachment.
            let marker = ConversationEntryEncryption.decrypted(fingerprint: (legacy ? "pgp27:" : "ox:") + (OpenPGPKeyStore.shared.active(account: self.account.stringValue) ?? "pending"))
            DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing_error(.displayed, errorMessage: error.localizedDescription), sender: .occupant(nickname: self.nickname, jid: nil), type: attachment == nil ? .message : .attachment, timestamp: Date(), stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: text, appendix: attachment, options: .init(recipient: .none, encryption: marker, isMarkable: false), linkPreviewAction: .none, completionHandler: { id in
                if let original = original { _ = DownloadStore.instance.store(original, filename: attachment?.filename ?? original.lastPathComponent, with: "\(id)") }
                completion?()
            })
            self.openPGPFailure(error)
        }
        guard features.contains(.openpgp), let client = context as? XMPPClient, client.isConnected, state == .joined else {
            failed(OpenPGPCrypto.Failure("OpenPGP requires a private, non-anonymous room and a complete member list."))
            return;
        };
        resolveOpenPGPMembers { membership in
            guard case .success(let members) = membership else {
                if case .failure(let error) = membership { failed(error) }
                return;
            };
            let encrypt: (@escaping (Result<Message, Error>) -> Void) -> Void = { callback in
                if legacy { OpenPGPLegacyService.shared.encrypt(message: message, client: client, recipients: members, completion: callback) }
                else { OpenPGPService.shared.encrypt(message: message, client: client, recipients: members, completion: callback) }
            }
            encrypt { result in
            switch result {
            case .failure(let error): failed(error);
            case .success(let sealed):
                guard self.membershipSnapshot.matches(members.map { $0.stringValue }) else {
                    failed(OpenPGPCrypto.Failure(NSLocalizedString("Group membership changed during encryption. The message has not been sent. Please retry.", comment: "MUC membership race")))
                    return
                }
                super.send(message: sealed, completionHandler: { result in
                    switch result {
                    case .failure(let error): failed(error); return;
                    case .success:
                        let encryption = ConversationEntryEncryption.decrypted(fingerprint: (legacy ? "pgp27:" : "ox:") + (OpenPGPKeyStore.shared.active(account: self.account.stringValue) ?? ""));
                        if let correction = correction {
                            DBChatHistoryStore.instance.correctMessage(for: self, stanzaId: correction, sender: .occupant(nickname: self.nickname, jid: nil), data: text, correctionStanzaId: sealed.id ?? UUID().uuidString, correctionTimestamp: Date(), newState: .outgoing(.sent));
                        } else {
                            DBChatHistoryStore.instance.appendItem(for: self, state: .outgoing(.sent), sender: .occupant(nickname: self.nickname, jid: nil), type: attachment == nil ? .message : .attachment, timestamp: Date(), stanzaId: sealed.id, serverMsgId: nil, remoteMsgId: nil, data: text, appendix: attachment, options: .init(recipient: .none, encryption: encryption, isMarkable: true), linkPreviewAction: .none, completionHandler: { id in
                                if let original = original { _ = DownloadStore.instance.store(original, filename: attachment?.filename ?? original.lastPathComponent, with: "\(id)") };
                            });
                        };
                    };
                    completion?();
                });
            };
        };
        };
    }
    func resolveOpenPGPMembers(completion: @escaping (Result<[BareJID], Error>) -> Void) {
        guard let muc = context?.module(.muc) else { completion(.failure(OpenPGPCrypto.Failure("Connect this account first."))); return };
        let affiliations: [MucAffiliation] = [.member, .admin, .owner];
        func fetch(_ index: Int, _ members: [BareJID]) {
            guard index < affiliations.count else {
                let all = Array(Set(members));
                guard all.contains(self.account) else { completion(.failure(OpenPGPCrypto.Failure(NSLocalizedString("The server did not return a complete room member list.", comment: "MUC membership")))); return };
                completion(.success(all)); return;
            };
            muc.getRoomAffiliations(from: self, with: affiliations[index], completionHandler: { result in
                switch result {
                case .success(let entries): fetch(index + 1, members + entries.map { $0.jid.bareJid });
                case .failure(let error): completion(.failure(error));
                };
            });
        };
        fetch(0, []);
    }
    private func openPGPFailure(_ error: Error, title: String = "OpenPGP (OX)") {
        DispatchQueue.main.async {
            let alert = UIAlertController(title: title, message: NSLocalizedString(error.localizedDescription, comment: ""), preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default));
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive };
            var presenter = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController;
            while let next = presenter?.presentedViewController { presenter = next };
            if let presenter = presenter, OpenPGPKeyConflictPresenter.present(error, account: self.account, from: presenter) { return }
            presenter?.present(alert, animated: true);
        };
    }

    public func sendPrivateMessage(to occupant: MucOccupant, text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard state == .joined, self.occupant(nickname: occupant.nickname) === occupant else {
            openPGPFailure(OpenPGPCrypto.Failure("The participant is no longer available in this room."), title: NSLocalizedString("Private message", comment: "action label")); return;
        }
        // MUC PMs always use plaintext to room/nick, independently of the
        // normal conversation's encryption setting. No real-JID/key lookup.
        let message = self.createPrivateMessage(text, recipientNickname: occupant.nickname);
        let options = ConversationEntry.Options(recipient: .occupant(nickname: occupant.nickname), encryption: .none, isMarkable: false)
        let timestamp = Date()
        self.send(message: message) { [weak self] result in
            guard let self = self else { return }
            let state: ConversationEntryState
            switch result {
            case .success: state = .outgoing(.sent)
            case .failure(let error):
                state = .outgoing_error(.displayed, errorMessage: error.localizedDescription)
                self.openPGPFailure(error, title: NSLocalizedString("Private message", comment: "action label"))
            }
            DBChatHistoryStore.instance.appendItem(for: self, state: state, sender: .occupant(nickname: self.options.nickname, jid: nil), type: .message, timestamp: timestamp, stanzaId: message.id, serverMsgId: nil, remoteMsgId: nil, data: text, appendix: nil, options: options, linkPreviewAction: .none, completionHandler: nil)
        }
    }
    
    public func moderate(entry: ConversationEntry, completionHandler: @escaping (Result<Void,XMPPError>)->Void) {
        guard roomFeatures.contains(.messageModeration), let stableIds = DBChatHistoryStore.instance.stableIds(forId: entry.id), let remoteId = stableIds.remote else {
            completionHandler(.failure(.feature_not_implemented));
            return;
        }
        moderateMessage(id: remoteId, completionHandler: completionHandler);
    }
    
    public func canSendChatMarker() -> Bool {
        return self.roomFeatures.contains(.membersOnly) && self.roomFeatures.contains(.nonAnonymous);
    }
    
    public func sendChatMarker(_ marker: Message.ChatMarkers, andDeliveryReceipt receipt: Bool) {
        guard Settings.confirmMessages else {
            return;
        }
        
        guard ((self.context as? XMPPClient)?.state ?? .disconnected()) == .connected(), self.state == .joined else {
            return;
        }
        
        if self.options.confirmMessages && canSendChatMarker() {
            let message = self.createMessage();
            message.chatMarkers = marker;
            message.hints = [.store]
            if receipt {
                message.messageDelivery = .received(id: marker.id)
            }
            self.send(message: message, completionHandler: nil);
        } else if case .displayed(_) = marker {
            let message = self.createPrivateMessage(recipientNickname: self.nickname);
            message.chatMarkers = marker;
            message.hints = [.store]
            self.send(message: message, completionHandler: nil);
        }
        
    }
    
    private class RoomDisplayableId: DisplayableIdProtocol {
        
        @Published
        var displayName: String
        var displayNamePublisher: Published<String>.Publisher {
            return $displayName;
        }
        
        @Published
        var status: Presence.Show?
        var statusPublisher: Published<Presence.Show?>.Publisher {
            return $status;
        }
        
        @Published
        var description: String?;
        var descriptionPublisher: Published<String?>.Publisher {
            return $description;
        }
        
        let avatar: Avatar;
        var avatarPublisher: AnyPublisher<UIImage?, Never> {
            return avatar.avatarPublisher.replaceNil(with: AvatarManager.instance.defaultGroupchatAvatar).eraseToAnyPublisher();
        }
        
        init(displayName: String, status: Presence.Show?, avatar: Avatar, description: String?) {
            self.displayName = displayName;
            self.description = description;
            self.status = status;
            self.avatar = avatar;
        }
        
    }
}

public struct RoomOptions: Codable, ChatOptionsProtocol, Equatable {
    
    public var name: String?;
    public let nickname: String;
    public var password: String?;

    var encryption: ChatEncryption?;
    private var notificationPreference = GroupNotificationPreference();
    public var notificationOverride: ConversationNotification? {
        get { notificationPreference.explicit }
        set { notificationPreference.explicit = newValue }
    }
    public var notifications: ConversationNotification {
        get { notificationPreference.resolved(defaultValue: Settings.groupNotifications) }
        set { notificationPreference.explicit = newValue }
    }
    public var confirmMessages: Bool = true;

    init(nickname: String, password: String?) {
        self.nickname = nickname;
        self.password = password;
    }
    
    init() {
        nickname = "";
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self);
        encryption = try container.decodeIfPresent(String.self, forKey: .encryption).flatMap(ChatEncryption.init(rawValue: ));
        name = try container.decodeIfPresent(String.self, forKey: .name)
        nickname = try container.decodeIfPresent(String.self, forKey: .nick) ?? "";
        password = try container.decodeIfPresent(String.self, forKey: .password)
        notificationPreference = try GroupNotificationPreference(from: decoder);
        confirmMessages = try container.decodeIfPresent(Bool.self, forKey: .confirmMessages) ?? true;
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self);
        try container.encodeIfPresent(encryption?.rawValue, forKey: .encryption);
        try container.encodeIfPresent(name, forKey: .name);
        try container.encodeIfPresent(nickname, forKey: .nick);
        try container.encodeIfPresent(password, forKey: .password);
        try notificationPreference.encode(to: encoder);
        try container.encode(confirmMessages, forKey: .confirmMessages)
    }
     
    public func equals(_ options: ChatOptionsProtocol) -> Bool {
        guard let options = options as? RoomOptions else {
            return false;
        }
        return options == self;
    }
    
    enum CodingKeys: String, CodingKey {
        case encryption = "encrypt"
        case name = "name";
        case nick = "nick";
        case password = "password";
        case notifications = "notifications";
        case confirmMessages = "confirmMessages"
    }
}
