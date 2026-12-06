import Foundation
import Sentry

@main
struct CallDiagnosticsTests {
    static func main() throws {
        // Never start the SDK in this test: no requests reach the production DSN.
        precondition(CallDiagnosticPolicy.defaultMode(receipt: nil) == .normal)
        precondition(CallDiagnosticPolicy.defaultMode(receipt: URL(fileURLWithPath: "/receipt/sandboxReceipt")) == .verbose)
        precondition(CallDiagnosticPolicy.defaultMode(receipt: nil, debug: true) == .verbose)
        precondition(CallDiagnosticPolicy.validIdentifier("global") && !CallDiagnosticPolicy.validIdentifier("jid@example.org"))
        let options = Options()
        CallDiagnostics.configure(options)
        precondition(!options.sendDefaultPii && !options.enableCrashHandler)
        precondition(!options.enableNetworkTracking && !options.enableNetworkBreadcrumbs)
        precondition(!options.enableCaptureFailedRequests && !options.enableSwizzling)
        precondition(!options.enableAutoBreadcrumbTracking && options.maxBreadcrumbs == 0)
        precondition(!options.enableAutoSessionTracking && !options.enableAppHangTracking)

        var candidates = CallCandidateBuffer<Int>()
        candidates.append(1)
        candidates.append(2)
        precondition(candidates.drain(ready: false).isEmpty && candidates.count == 2)
        precondition(candidates.drain(ready: true) == [1, 2])
        precondition(candidates.drain(ready: true).isEmpty)
        for i in 0..<256 { precondition(candidates.append(i)) }
        precondition(!candidates.append(999) && candidates.count == 256)

        let trace = CallDiagnosticTrace(incoming: true, video: false)
        DispatchQueue.concurrentPerform(iterations: 1000) { i in trace.record(.iceState, code: i) }
        precondition((trace.payload["steps"] as! [[String: Any]]).count == 80)
        precondition(trace.firstReport(of: .iceFailed) && !trace.firstReport(of: .iceFailed))
        precondition(trace.firstReport(of: .connectionTimeout))

        let secret = "PRIVATE-CANARY-jid@example.test-password-SDP-192.0.2.1"
        let source = Event(level: .error)
        source.logger = "blabber.calls"
        source.message = SentryMessage(formatted: secret)
        let user = User()
        user.email = secret
        source.user = user
        let request = SentryRequest()
        request.url = secret
        source.request = request
        let crumb = Breadcrumb()
        crumb.message = secret
        source.breadcrumbs = [crumb]
        source.context = ["device": ["name": secret, "id": secret, "model": "iPhone"], "custom": ["key": secret]]
        var payload = trace.payload
        payload["secret"] = secret
        payload["steps"] = [["stage": "iceState", "elapsed_ms": 4, "code": 5, "sdp": secret],
                            ["stage": secret, "elapsed_ms": 1]]
        source.extra = ["call": payload, "secret": secret]
        source.tags = ["call_failure": "iceFailed", "jid": secret]
        source.exceptions = [Exception(value: secret, type: "Error")]
        let clean = CallDiagnostics.sanitize(source)!
        let encoded = try JSONSerialization.data(withJSONObject: clean.serialize(), options: [.sortedKeys])
        let text = String(decoding: encoded, as: UTF8.self)
        precondition(!text.contains(secret) && !text.contains("sdp") && !text.contains("custom"))
        precondition(clean.user == nil && clean.request == nil && clean.exceptions == nil)
        precondition(clean.breadcrumbs?.isEmpty ?? true)
        precondition(text.contains("iceFailed") && text.contains("iPhone"))
        let call = CallDiagnosticTrace(incoming: false, video: true, account: secret)
        call.recordError(.remoteDescription, error: NSError(domain: secret, code: 17, userInfo: [NSLocalizedDescriptionKey: "SDP parse failed " + secret]))
        call.record(.connected); call.record(.userHangup)
        precondition(call.hasConnected && call.userEnded)
        source.extra = ["call": call.payload, "sequence": 7, "secret": secret]
        source.tags = ["call_stage": "remoteDescription", "diagnostic_mode": "verbose", "client_id": UUID().uuidString, "policy_rule": "global", "jid": secret]
        let progress = CallDiagnostics.sanitize(source)!
        let progressText = String(decoding: try JSONSerialization.data(withJSONObject: progress.serialize()), as: UTF8.self)
        precondition(!progressText.contains(secret) && progressText.contains("error_hints") && progressText.contains("parse"))
        source.extra?["sequence"] = 401
        precondition(CallDiagnostics.sanitize(source) == nil)
        source.logger = "unrelated"
        precondition(CallDiagnostics.sanitize(source) == nil)
        source.logger = "blabber.calls"
        source.tags = ["call_failure": secret]
        precondition(CallDiagnostics.sanitize(source) == nil)
        payload["direction"] = secret
        precondition(CallDiagnostics.safePayload(payload) == nil)
        print("Call diagnostics: native SDK privacy filtering, disabled integrations, concurrency and early ICE retention PASS")
    }
}
