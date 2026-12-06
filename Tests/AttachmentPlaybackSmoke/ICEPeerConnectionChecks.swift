import Foundation
import WebRTC

/// Exercise the same pinned M122 SDK as the app, without media or remote peers.
enum ICEPeerConnectionChecks {
    static func run() throws {
        RTCInitializeSSL()
        let factory = RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory())
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        func peer(_ urls: [String], credentials: Bool = false) -> RTCPeerConnection? {
            let config = RTCConfiguration()
            config.sdpSemantics = .unifiedPlan
            // No candidate prefetch, audio/video tracks or offers: this test
            // checks local configuration acceptance, not network connectivity.
            config.iceCandidatePoolSize = 0
            config.iceServers = urls.map { RTCIceServer(urlStrings: [$0], username: credentials ? "fixture" : nil, credential: credentials ? "fixture" : nil) }
            return factory.peerConnection(with: config, constraints: constraints, delegate: nil)
        }
        if let invalid = peer(["stun:127.0.0.1:3478?transport=udp"]) {
            invalid.close()
            throw NSError(domain: "ICEPeerConnectionChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: "Pinned WebRTC unexpectedly accepted the malformed STUN URL; reassess the regression"])
        }
        guard let uri = ICEServerURI.make(type: "stun", host: "127.0.0.1", port: 3478, transport: "udp", hasCredentials: false), let valid = peer([uri]) else {
            throw NSError(domain: "ICEPeerConnectionChecks", code: 2, userInfo: [NSLocalizedDescriptionKey: "WebRTC rejected the corrected production STUN URL"])
        }
        valid.close()
        let urls = [ICEServerURI.make(type: "stun", host: "127.0.0.1", port: 3478, transport: "udp", hasCredentials: false),
                    ICEServerURI.make(type: "turn", host: "127.0.0.1", port: 3478, transport: "udp", hasCredentials: true),
                    ICEServerURI.make(type: "turn", host: "127.0.0.1", port: 3478, transport: "tcp", hasCredentials: true)].compactMap { $0 }
        guard let mixed = peer(urls, credentials: true) else {
            throw NSError(domain: "ICEPeerConnectionChecks", code: 3, userInfo: [NSLocalizedDescriptionKey: "WebRTC rejected corrected mixed STUN/TURN configuration"])
        }
        mixed.close()
        print("Pinned WebRTC peer creation PASS: old STUN query rejected; production STUN and mixed TURN URLs accepted")
    }
}
