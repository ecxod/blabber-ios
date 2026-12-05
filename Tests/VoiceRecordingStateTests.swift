import Foundation

@main
struct VoiceRecordingStateTests {
    static func main() {
        var state = VoiceRecordingState();
        precondition(!state.play() && !state.stop());
        let cancelled = state.begin();
        state.reset();
        precondition(!state.authorize(cancelled), "Permission after dismissal must not activate the microphone");
        let superseded = state.begin();
        let current = state.begin();
        precondition(!state.authorize(superseded));
        precondition(state.authorize(current));
        precondition(!state.authorize(current), "Permission callback is one-shot");
        precondition(!state.play(), "Playback cannot start while recording");
        precondition(state.stop() && state.phase == .stopped);
        precondition(state.play() && state.phase == .playing);
        precondition(state.stop() && state.phase == .stopped);
        // Reopening the same view after preview must start as recording again.
        for _ in 0..<3 {
            state.reset();
            let request = state.begin();
            precondition(state.phase == .requestingPermission);
            precondition(!state.stop() && !state.play());
            precondition(state.authorize(request));
            precondition(state.phase == .recording);
            precondition(state.stop() && state.phase == .stopped, "Stop must stop every subsequent recording");
            precondition(state.play());
            precondition(state.stop()); // also used on natural playback completion
        }
        state.reset();
        precondition(state.phase == .idle);
        print("Voice recording lifecycle passed: repeated stop/preview sessions, cancellation and stale permission callbacks");
    }
}
