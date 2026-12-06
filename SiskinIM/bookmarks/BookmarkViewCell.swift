//
// BookmarkViewCell.swift
//
// Siskin IM
// Copyright (C) 2022 "Tigase, Inc." <office@tigase.com>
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
import UIKit
import Martin
import Combine

public class BookmarkViewCell: UITableViewCell {
 
    @IBOutlet var avatarView: AvatarView!;
    @IBOutlet var nameLabel: UILabel!;
    @IBOutlet var jidLabel: UILabel!;
    
    private var avatar: Avatar? {
        didSet {
            avatar?.avatarPublisher.map({ $0 ?? AvatarManager.instance.defaultGroupchatAvatar }).receive(on: DispatchQueue.main).assign(to: \.avatar, on: avatarView).store(in: &cancellables);
        }
    }
    
    private var cancellables: Set<AnyCancellable> = [];
    var directoryOccupants: (count: Int, date: String)? {
        didSet { updateDetails() }
    }

    private func updateDetails() {
        guard let bookmark = bookmark else { jidLabel.text = nil; return }
        var details = BookmarkListPreferences.showJID ? [bookmark.jid.stringValue] : []
        let room = DBChatStore.instance.conversation(for: bookmark.account, with: bookmark.jid.bareJid) as? Room
        if let room = room, case .joined = room.state {
            details.append(String.localizedStringWithFormat(NSLocalizedString("%d participants", comment: "room occupants"), room.occupants.count))
        } else if let snapshot = directoryOccupants {
            details.append(String.localizedStringWithFormat(NSLocalizedString("%d participants · As of %@", comment: "dated room occupants"), snapshot.count, snapshot.date))
        } else {
            details.append(NSLocalizedString("Participant count unavailable", comment: "unknown room occupants"))
        }
        if let room = room, room.lastActivity != nil {
            let date = DateFormatter.localizedString(from: room.timestamp, dateStyle: .short, timeStyle: .short)
            details.append(String.localizedStringWithFormat(NSLocalizedString("Last message here: %@", comment: "last locally known room message"), date))
        } else {
            details.append(NSLocalizedString("No messages stored here", comment: "no local room messages"))
        }
        jidLabel.numberOfLines = 0
        jidLabel.text = details.joined(separator: "\n")
        jidLabel.isHidden = false
        jidLabel.accessibilityIdentifier = "bookmarkRoomActivity"
    }
    
    var bookmark: BookmarkItem? {
        didSet {
            cancellables.removeAll();
            if let bookmark = self.bookmark {
                avatar = AvatarManager.instance.avatarPublisher(for: .init(account: bookmark.account, jid: bookmark.jid.bareJid, mucNickname: nil));
                nameLabel.text = bookmark.name;
                directoryOccupants = nil
                if let room = DBChatStore.instance.conversation(for: bookmark.account, with: bookmark.jid.bareJid) as? Room {
                    room.occupantsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateDetails() }.store(in: &cancellables)
                    room.statePublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateDetails() }.store(in: &cancellables)
                    room.timestampPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateDetails() }.store(in: &cancellables)
                    room.lastActivityPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateDetails() }.store(in: &cancellables)
                }
                updateDetails()
                if BookmarkListPreferences.sortByAccount {
                    nameLabel.text = "\(bookmark.name) · \(bookmark.account.stringValue)";
                };
            } else {
                avatar = nil;
                directoryOccupants = nil
                updateDetails()
            }
        }
    }
    
}
