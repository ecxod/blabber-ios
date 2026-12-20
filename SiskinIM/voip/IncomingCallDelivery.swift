import Foundation

/// A socket proposal and a VoIP push may describe the same call. PushKit still
/// needs a CallKit report, using the UUID already registered for that call.
enum IncomingCallDelivery {
    enum Source { case liveConnection, pushKit }

    /// XEP-0184 acknowledges the message's wire ID, not the Jingle session ID.
    /// Bodyless call proposals bypass the normal chat-history receipt path.
    static func receiptID(stanzaID: String?, proposalID: String?, media: [String],
                          requested: Bool, liveIncoming: Bool) -> String? {
        guard requested, liveIncoming,
              let stanzaID = stanzaID, !stanzaID.isEmpty, stanzaID.utf8.count <= 1024,
              let proposalID = proposalID, !proposalID.isEmpty, proposalID.utf8.count <= 1024,
              !media.isEmpty, media.allSatisfy({ $0 == "audio" || $0 == "video" }) else { return nil }
        return stanzaID
    }

    @discardableResult
    static func completeExisting(uuid: UUID?, source: Source,
                                 reportPush: (UUID, @escaping () -> Void) -> Void,
                                 completion: @escaping () -> Void) -> Bool {
        guard let uuid = uuid else { return false }
        switch source {
        case .liveConnection: completion()
        case .pushKit: reportPush(uuid, completion)
        }
        return true
    }
}
