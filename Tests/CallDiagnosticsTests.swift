import Foundation

@main
struct CallDiagnosticsTests {
    static func main() throws {
        let defaults = UserDefaults.standard
        let oldPreference = defaults.object(forKey: "blabberCallDiagnosticsEnabled")
        let oldID = defaults.string(forKey: "blabber.diagnostics.installation")
        defer {
            if let oldPreference = oldPreference { defaults.set(oldPreference, forKey: "blabberCallDiagnosticsEnabled") }
            else { defaults.removeObject(forKey: "blabberCallDiagnosticsEnabled") }
        }
        defaults.set(true, forKey: "blabberCallDiagnosticsEnabled")
        precondition(!CallDiagnostics.enabled)
        precondition(CallDiagnosticPolicy.defaultMode(receipt: nil) == .off)
        precondition(CallDiagnosticPolicy.defaultMode(receipt: URL(fileURLWithPath: "/receipt/sandboxReceipt")) == .off)
        precondition(CallDiagnosticPolicy.defaultMode(receipt: nil, debug: true) == .off)
        var accountProviderInvoked = false
        CallDiagnostics.configureRemote { accountProviderInvoked = true; return ["synthetic@example.test"] }
        CallDiagnostics.start()
        CallDiagnostics.refreshPolicy()
        CallDiagnostics.setEnabled(true)
        precondition(!accountProviderInvoked && !CallDiagnostics.enabled)
        precondition(CallDiagnostics.mode(account: "synthetic@example.test") == .off)
        precondition(defaults.string(forKey: "blabber.diagnostics.installation") == oldID)

        let trace = CallDiagnosticTrace(incoming: false, video: false)
        DispatchQueue.concurrentPerform(iterations: 1000) { i in trace.record(.iceState, code: i) }
        precondition((trace.payload["steps"] as! [[String: Any]]).isEmpty)
        trace.record(.messageReject, code: 0)
        precondition(trace.remotelyDeclined && !trace.shouldReportEarlyEnd)
        CallDiagnostics.report(.endedBeforeConnected, trace: trace)
        CallDiagnostics.progress(.ended, trace: trace, sequence: 1)
        var candidates = CallCandidateBuffer<Int>()
        candidates.append(1); candidates.append(2)
        precondition(candidates.drain(ready: false).isEmpty && candidates.drain(ready: true) == [1, 2])
        print("Release diagnostics PASS: SDK-free build, always off, no account lookup or installation ID, no verbose event collection; call lifecycle preserved")
    }
}
