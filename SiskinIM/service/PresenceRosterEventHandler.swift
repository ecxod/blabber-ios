//
// PresenceRosterEventHandler.swift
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

import Foundation
import Martin
import Combine

class PresenceRosterEventHandler: XmppServiceExtension {
    
    public static let instance = PresenceRosterEventHandler();
    
    private init() {
    }
    
    func register(for client: XMPPClient, cancellables: inout Set<AnyCancellable>) {
        let update: (XmppService.Status) -> Void = { [weak client] status in
            guard let client = client else { return }
            let value = AccountPresencePreferences.value(account: client.userBareJid)
            let presenceModule = client.module(.presence)
            presenceModule.initialPresence = status.sendInitialPresence
            if status.sendInitialPresence && value.availability != .offline {
                presenceModule.setPresence(show: value.availability.show ?? status.show, status: value.message ?? status.message, priority: nil)
            }
        }
        XmppService.instance.expectedStatus.sink(receiveValue: update).store(in: &cancellables)
        NotificationCenter.default.publisher(for: AccountPresencePreferences.changed).sink { [weak client] note in
            guard let client = client, note.userInfo?["account"] as? String == client.userBareJid.stringValue else { return }
            update(XmppService.instance.expectedStatus.value)
        }.store(in: &cancellables)
        var lastSigningKey = OpenPGPKeyStore.shared.active(account: client.userBareJid.stringValue)
        NotificationCenter.default.publisher(for: OpenPGPKeyStore.changed).sink { [weak client] _ in
            guard let client = client else { return }
            let active = OpenPGPKeyStore.shared.active(account: client.userBareJid.stringValue)
            guard active != lastSigningKey else { return }
            lastSigningKey = active
            update(XmppService.instance.expectedStatus.value)
        }.store(in: &cancellables)
        client.module(.presence).subscriptionPublisher.sink(receiveValue: { [weak client] change in
            guard let client = client else {
                return;
            }
            switch change.action {
            case .subscribe:
                InvitationManager.instance.addPresenceSubscribe(for: client.userBareJid, from: change.jid);
            default:
                break;
            }
        }).store(in: &cancellables);
    }
        
}
