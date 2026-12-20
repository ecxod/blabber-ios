import Foundation

/// A socket proposal and a VoIP push may describe the same call. PushKit still
/// needs a CallKit report, using the UUID already registered for that call.
enum IncomingCallDelivery {
    enum Source { case liveConnection, pushKit }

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
