import Foundation

/// Every recording starts a fresh permission request. A dismissed or superseded
/// request must never start the microphone from a delayed permission callback.
struct VoiceRecordingState {
    enum Phase { case idle, requestingPermission, recording, stopped, playing }
    private(set) var phase: Phase = .idle;
    private var permissionRequest: UUID?;

    mutating func begin() -> UUID {
        let request = UUID();
        permissionRequest = request;
        phase = .requestingPermission;
        return request;
    }

    func isAwaitingPermission(_ request: UUID) -> Bool {
        return phase == .requestingPermission && permissionRequest == request;
    }

    mutating func authorize(_ request: UUID) -> Bool {
        guard isAwaitingPermission(request) else { return false };
        permissionRequest = nil;
        phase = .recording;
        return true;
    }

    @discardableResult mutating func stop() -> Bool {
        guard phase == .recording || phase == .playing else { return false };
        phase = .stopped;
        return true;
    }

    mutating func play() -> Bool {
        guard phase == .stopped else { return false };
        phase = .playing;
        return true;
    }

    mutating func reset() {
        permissionRequest = nil;
        phase = .idle;
    }
}

// Coordinate our inline player and recorder before either activates the shared
// audio session, so preview audio cannot continue into a new voice recording.
extension Notification.Name {
    static let blabberAudioWillBegin = Notification.Name("BlabberAudioWillBegin");
}
