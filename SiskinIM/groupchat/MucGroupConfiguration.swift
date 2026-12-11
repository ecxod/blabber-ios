import Foundation
import Martin

/// Owner changes always start with a fresh server form and preserve unknown fields.
enum MucGroupConfiguration {
    private static func owner(_ room: Room) -> Bool {
        room.state == .joined && room.context?.isConnected == true && room.affiliation == .owner
    }
    private static func failure(_ text: String) -> Error { OpenPGPCrypto.Failure(NSLocalizedString(text, comment: "MUC configuration error")) }

    static func change(room: Room, edit: @escaping (JabberDataElement) throws -> Void, completion: @escaping (Result<Void, Error>) -> Void) {
        guard owner(room), let muc = room.context?.module(.muc) else { completion(.failure(failure("Only a connected group owner can change these settings."))); return }
        muc.getRoomConfiguration(roomJid: JID(room.jid)) { result in
            do {
                let form = try result.get()
                guard owner(room) else { throw failure("Your group permissions have changed. Refresh the member list.") }
                try edit(form)
                muc.setRoomConfiguration(roomJid: JID(room.jid), configuration: form) { result in
                    completion(result.mapError { $0 as Error })
                }
            } catch { completion(.failure(error)) }
        }
    }
    static func rename(room: Room, name: String, completion: @escaping (Result<Void, Error>) -> Void) {
        change(room: room, edit: { form in
            guard let field: TextSingleField = form.getField(named: "muc#roomconfig_roomname") else { throw failure("The server does not offer a group name field.") }
            field.value = name
        }) { result in
            if case .success = result { room.updateRoom(name: name) }
            completion(result)
        }
    }
    static func moderate(room: Room, enabled: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        change(room: room, edit: { form in
            guard let field: BooleanField = form.getField(named: "muc#roomconfig_moderatedroom") else { throw failure("The server does not offer moderated group settings.") }
            field.value = enabled
        }) { result in
            switch result {
            case .failure: completion(result)
            case .success:
                refreshFeatures(room: room) { result in
                    completion(result.flatMap { features in
                        features.contains("muc_moderated") == enabled ? .success(()) : .failure(failure("The server did not confirm the moderation setting."))
                    })
                }
            }
        }
    }
    private static func refreshFeatures(room: Room, install: Bool = true, completion: @escaping (Result<Set<String>, Error>) -> Void) {
        guard let disco = room.context?.module(.disco) else { completion(.failure(failure("Connect this account first."))); return }
        disco.getInfo(for: JID(room.jid), completionHandler: { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let info):
                if install { room.roomFeatures = Set(info.features.compactMap { Room.Feature(rawValue: $0) }) }
                completion(.success(Set(info.features)))
            }
        })
    }
    static func prepareEncryption(room: Room, mode: ChatEncryption, completion: @escaping (Result<Void, Error>) -> Void) {
        guard [.omemo, .openpgp].contains(mode), owner(room), let muc = room.context?.module(.muc) else {
            completion(.failure(failure("Only a connected group owner can change these settings."))); return
        }
        // Preserve all current participants when making an open room members-only.
        let occupants = room.occupants
        guard occupants.allSatisfy({ $0.jid != nil || $0.nickname == room.nickname }) else {
            completion(.failure(failure("Some participant addresses are hidden. The group cannot be converted without preserving its participants."))); return
        }
        let affiliations: [MucAffiliation] = [.member, .admin, .owner]
        func fetch(_ index: Int, _ members: Set<BareJID>) {
            guard owner(room) else { completion(.failure(failure("Your group permissions have changed. Refresh the member list."))); return }
            guard index < affiliations.count else { configure(members); return }
            muc.getRoomAffiliations(from: room, with: affiliations[index]) { result in
                switch result {
                case .failure(let error): completion(.failure(error))
                case .success(let entries): fetch(index + 1, members.union(entries.map { $0.jid.bareJid }))
                }
            }
        }
        func configure(_ members: Set<BareJID>) {
            guard members.contains(room.account) else { completion(.failure(failure("The server did not return a complete room member list."))); return }
            // Validate support before adding any memberships. Re-read the form
            // again in change() after the membership IQ has completed.
            muc.getRoomConfiguration(roomJid: JID(room.jid)) { result in
                do {
                    let form = try result.get()
                    guard MucManagementRequest.prepareEncryption(form) else { throw failure("The server does not offer the privacy settings required for group encryption.") }
                    let current = room.occupants
                    guard current.allSatisfy({ $0.jid != nil || $0.nickname == room.nickname }) else {
                        throw failure("Some participant addresses are hidden. The group cannot be converted without preserving its participants.")
                    }
                    let missing = Set(current.filter { occupant in
                        guard let jid = occupant.jid?.bareJid else { return false }
                        return !members.contains(jid) && occupant.affiliation == .none
                    }.compactMap { $0.jid?.bareJid })
                    guard current.filter({ $0.affiliation != .none }).compactMap({ $0.jid?.bareJid }).allSatisfy({ members.contains($0) }) else {
                        throw failure("Memberships changed while preparing encryption. Refresh the member list and retry.")
                    }
                    guard owner(room) else { throw failure("Your group permissions have changed. Refresh the member list.") }
                    if missing.isEmpty { save() }
                    else {
                        muc.setRoomAffiliations(to: room, changedAffiliations: missing.map { .init(jid: JID($0), affiliation: .member) }) { result in
                            switch result {
                            case .success: save()
                            case .failure(let error): completion(.failure(error))
                            }
                        }
                    }
                } catch { completion(.failure(error)) }
            }
        }
        func save() {
            change(room: room, edit: { form in
                guard MucManagementRequest.prepareEncryption(form) else { throw failure("The server does not offer the privacy settings required for group encryption.") }
            }) { result in
                switch result {
                case .failure(let error):
                    completion(.failure(failure(error.localizedDescription + "\n" + NSLocalizedString("Memberships may already have been added. Review Members and bans before retrying.", comment: "partial MUC preparation"))))
                case .success:
                    refreshFeatures(room: room, install: false) { result in
                        switch result {
                        case .failure(let error): completion(.failure(error))
                        case .success(let features):
                            guard Set(["muc_membersonly", "muc_nonanonymous", "muc_hidden"]).isSubset(of: features) else {
                                completion(.failure(failure("The server did not confirm the group's privacy settings. Encryption was not enabled."))); return
                            }
                            room.roomFeatures = Set(features.compactMap { Room.Feature(rawValue: $0) })
                            room.refreshEncryptionMembers { result in
                                switch result {
                                case .failure(let error): completion(.failure(error))
                                case .success:
                                    room.updateOptions({ $0.encryption = mode }) { completion(.success(())) }
                                }
                            }
                        }
                    }
                }
            }
        }
        fetch(0, [])
    }
}
