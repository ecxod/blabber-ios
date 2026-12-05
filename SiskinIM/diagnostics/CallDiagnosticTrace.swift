import Foundation

/// No addresses, SDP, credentials or arbitrary error text enter this trace.
final class CallDiagnosticTrace {
    enum Stage: String {
        case created, ringing, connecting, connected, ended
        case callkitStart, callkitAnswer, callkitTimeout, audioActivated, audioDeactivated
        case discoveryStarted, discoveryUnavailable, discoveryFailed, discoveryComplete
        case stunServers, turnServers, peerCreated, microphonePermission
        case localOffer, localAnswer, localDescription, remoteDescription
        case signalingState, iceState, gatheringState, localCandidate, remoteCandidate
        case remoteCandidateQueued, remoteAudioTrack, remoteVideoTrack, sessionState
        case localHostCandidate, localReflexiveCandidate, localRelayCandidate
        case audioBytesSent, audioBytesReceived, audioTrackEnabled
    }
    enum Failure: String {
        case connectionTimeout, iceFailed, discoveryFailed, noIceServers
        case audioConfiguration, callkitStart, callkitAnswer, callkitTimeout
        case offer, answer, localDescription, remoteDescription, peerCreation
        case candidateRejected, endedBeforeConnected, diagnosticTest
        case connectionSnapshot
    }

    let id = UUID().uuidString
    let incoming: Bool
    let video: Bool
    private let started = ProcessInfo.processInfo.systemUptime
    private let lock = NSLock()
    private var steps: [[String: Any]] = []
    private var failures = Set<String>()

    init(incoming: Bool, video: Bool) {
        self.incoming = incoming
        self.video = video
        record(.created)
    }

    func record(_ stage: Stage, code: Int? = nil, count: Int? = nil) {
        var step: [String: Any] = ["stage": stage.rawValue,
                                   "elapsed_ms": Int((ProcessInfo.processInfo.systemUptime - started) * 1000)]
        if let code = code { step["code"] = code }
        if let count = count { step["count"] = max(0, min(count, 10000)) }
        lock.lock()
        defer { lock.unlock() }
        steps.append(step)
        if steps.count > 80 { steps.removeFirst(steps.count - 80) }
    }

    func firstReport(of failure: Failure) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return failures.insert(failure.rawValue).inserted
    }

    var payload: [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return ["call_id": id, "direction": incoming ? "incoming" : "outgoing",
                "media": video ? "audio_video" : "audio", "steps": steps]
    }
}
