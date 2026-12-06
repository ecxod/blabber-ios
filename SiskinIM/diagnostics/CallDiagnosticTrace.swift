import Foundation

/// No addresses, SDP, credentials or arbitrary error text enter this trace.
final class CallDiagnosticTrace {
    enum Stage: String {
        case created, ringing, connecting, connected, ended
        case uiPresented, userHangup, callkitRequested, callkitRegistered, callkitMissingCall, providerReset
        case voipPushReceived, voipPushDecoded, voipPushCallReported
        case clientUnavailable, capabilities, messageInitiation, iqInitiation, sessionInitiationFailed
        case messageAccept, messageReject, messageRetract, messageProceed
        case sessionTerminated, localSDPInvalid, cameraPermission, cameraUnavailable, cameraFailed
        case callkitStart, callkitAnswer, callkitAnswerFulfilled, callkitTimeout, audioConfigured, audioActivated, audioDeactivated
        case discoveryStarted, discoveryUnavailable, discoveryFailed, discoveryComplete
        case stunServers, turnServers, iceServicesRejected, peerCreated, microphonePermission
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
        case connectionSnapshot, callEnded, clientUnavailable, permissionDenied, sessionInitiation, localSDPInvalid, cameraFailed, missingCall
    }

    static let errorHints = ["sdp", "parse", "dtls", "fingerprint", "codec", "permission", "microphone", "camera", "timeout", "certificate", "ice", "network", "unreachable", "audio", "transport", "session", "resource", "not-acceptable", "service-unavailable", "forbidden"]
    func recordError(_ stage: Stage, error: Error) {
        let error = error as NSError
        let text = String(error.localizedDescription.prefix(2048)).lowercased()
        let hints = Self.errorHints.filter { text.contains($0) }
        record(stage, code: error.code, hints: hints)
    }

    let id = UUID().uuidString
    let incoming: Bool
    let video: Bool
    let account: String?
    private var sequence = 0
    private var connected = false
    private var deliberateEnd = false
    private enum RemoteEnd { case declined, cancelled, handledElsewhere }
    private var remoteEnd: RemoteEnd?
    private var failure: Failure?
    var hasConnected: Bool { lock.lock(); defer { lock.unlock() }; return connected }
    var userEnded: Bool { lock.lock(); defer { lock.unlock() }; return deliberateEnd }
    var remotelyDeclined: Bool { lock.lock(); defer { lock.unlock() }; return remoteEnd == .declined }
    var shouldReportEarlyEnd: Bool {
        lock.lock(); defer { lock.unlock() }
        return !connected && !deliberateEnd && remoteEnd == nil
    }
    var lastFailure: Failure? { lock.lock(); defer { lock.unlock() }; return failure }
    private let started = ProcessInfo.processInfo.systemUptime
    private let lock = NSLock()
    private var steps: [[String: Any]] = []
    private var failures = Set<String>()

    init(incoming: Bool, video: Bool, account: String? = nil) {
        self.incoming = incoming
        self.video = video
        self.account = account
        record(.created)
    }

    func record(_ stage: Stage, code: Int? = nil, count: Int? = nil, hints: [String] = []) {
        var step: [String: Any] = ["stage": stage.rawValue,
                                   "elapsed_ms": Int((ProcessInfo.processInfo.systemUptime - started) * 1000)]
        if let code = code { step["code"] = code }
        if !hints.isEmpty { step["error_hints"] = hints.filter { Self.errorHints.contains($0) } }
        if let count = count { step["count"] = max(0, min(count, 10000)) }
        lock.lock()
        sequence += 1
        let index = sequence
        if stage == .connected { connected = true }
        if stage == .userHangup { deliberateEnd = true }
        // JMI rejection/retraction and another own device handling the call
        // are normal outcomes. An unexplained termination remains a failure.
        if !connected && remoteEnd == nil {
            if code == 0 && stage == .messageReject && !incoming { remoteEnd = .declined }
            else if code == 0 && stage == .messageRetract && incoming { remoteEnd = .cancelled }
            else if code == 1 && incoming && (stage == .messageAccept || stage == .messageReject) { remoteEnd = .handledElsewhere }
        }
        steps.append(step)
        if steps.count > 80 { steps.removeFirst(steps.count - 80) }
        lock.unlock()
        CallDiagnostics.progress(stage, trace: self, sequence: index)
    }

    func firstReport(of failure: Failure) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if failure != .connectionSnapshot && failure != .diagnosticTest && failure != .callEnded { self.failure = failure }
        return failures.insert(failure.rawValue).inserted
    }

    var payload: [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return ["call_id": id, "direction": incoming ? "incoming" : "outgoing",
                "media": video ? "audio_video" : "audio", "steps": steps]
    }
}
