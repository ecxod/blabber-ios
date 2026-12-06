import Foundation

// Test the production trace without linking/starting Sentry or sending events.
enum CallDiagnostics {
    static func progress(_ stage: CallDiagnosticTrace.Stage, trace: CallDiagnosticTrace, sequence: Int) {}
}

@main
struct CallEndTests {
    static func main() {
        let rejected = CallDiagnosticTrace(incoming: false, video: false)
        rejected.record(.messageReject, code: 0) // The peer, not an own-device carbon.
        rejected.record(.sessionTerminated)
        rejected.record(.ended)
        precondition(rejected.remotelyDeclined && !rejected.shouldReportEarlyEnd)
        // Verbose events may evict the reject step; retain its actual outcome.
        for _ in 0..<100 { rejected.record(.iceState) }
        precondition(rejected.remotelyDeclined && !rejected.shouldReportEarlyEnd)

        let cancelled = CallDiagnosticTrace(incoming: true, video: false)
        cancelled.record(.messageRetract, code: 0)
        cancelled.record(.sessionTerminated)
        precondition(!cancelled.remotelyDeclined && !cancelled.shouldReportEarlyEnd)
        for stage in [CallDiagnosticTrace.Stage.messageAccept, .messageReject] {
            let elsewhere = CallDiagnosticTrace(incoming: true, video: false)
            elsewhere.record(stage, code: 1)
            precondition(!elsewhere.remotelyDeclined && !elsewhere.shouldReportEarlyEnd)
        }

        let unexplained = CallDiagnosticTrace(incoming: false, video: false)
        unexplained.record(.sessionTerminated)
        precondition(unexplained.shouldReportEarlyEnd, "Unexplained setup failures must remain visible")
        for incoming in [true, false] {
            let hangup = CallDiagnosticTrace(incoming: incoming, video: false)
            hangup.record(.userHangup)
            precondition(!hangup.shouldReportEarlyEnd)
            let connected = CallDiagnosticTrace(incoming: incoming, video: true)
            connected.record(.connected)
            connected.record(.messageReject, code: 0)
            precondition(!connected.remotelyDeclined && !connected.shouldReportEarlyEnd, "Late reject changed a connected call")
        }

        // These directions/senders cannot explain rejection of our outgoing call.
        for (incoming, stage, code) in [(true, CallDiagnosticTrace.Stage.messageReject, 0),
                                        (false, .messageReject, 1),
                                        (false, .messageRetract, 0),
                                        (false, .messageAccept, 0),
                                        (false, .messageProceed, 0)] {
            let unrelated = CallDiagnosticTrace(incoming: incoming, video: false)
            unrelated.record(stage, code: code)
            precondition(!unrelated.remotelyDeclined && unrelated.shouldReportEarlyEnd)
        }
        print("Call endings PASS: remote decline, cancellation, own-device handling, connected calls and real early failures")
    }
}
