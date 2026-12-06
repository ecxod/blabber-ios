import AVFoundation

enum CallAudioChecks {
    static func run() throws {
        // Configuration only: do not activate audio, request microphone access,
        // create media, initialize CallKit or contact any participant.
        let session = AVAudioSession.sharedInstance()
        let category = session.category, mode = session.mode, options = session.categoryOptions
        defer { try? session.setCategory(category, mode: mode, options: options) }
        for video in [false, true] {
            try AudioSesion.configureCall(video: video)
            SmokeApp.check(session.category == .playAndRecord, "CallKit must get a recording/playback category before answer fulfillment")
            SmokeApp.check(session.mode == (video ? .videoChat : .voiceChat), "Call audio mode must match its media without a call window")
            SmokeApp.check(session.categoryOptions.contains(.allowBluetooth), "Calls must retain hands-free Bluetooth routing")
        }
        print("Native call audio configuration PASS: voice/video prepared without UI, activation or microphone access")
    }
}
