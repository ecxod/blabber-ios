import Foundation
import Sentry

enum CallDiagnostics {
    // Public ingestion key, not an administrative API token. This endpoint is
    // Christian's own GlitchTip instance; chat networking keeps its existing policy.
    static let dsn = "https://641ce83ef5bc4312991d52546e10b840@sentry.zp1.net/47"
    static let preferenceKey = "blabberCallDiagnosticsEnabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true }

    private static let lock = NSLock()
    private static var started = false
    private static var timer: DispatchSourceTimer?
    private static var accounts: () -> [String] = { [] }
    private static var policies: [String: (CallDiagnosticPolicy, Date)] = [:]
    private static var refreshing = Set<String>()
    private static var lastRefresh = Date.distantPast
    private static let endpoint = URL(string: "https://xmpp.de/api/blabber-diagnostics.php")!
    static let clientID: String = {
        let key = "blabber.diagnostics.installation"
        if let value = UserDefaults.standard.string(forKey: key), UUID(uuidString: value) != nil { return value }
        let value = UUID().uuidString; UserDefaults.standard.set(value, forKey: key); return value
    }()
    static var defaultMode: CallDiagnosticPolicy.Mode {
        #if DEBUG
        return .verbose
        #else
        return CallDiagnosticPolicy.defaultMode(receipt: Bundle.main.appStoreReceiptURL)
        #endif
    }
    static func mode(account: String?) -> CallDiagnosticPolicy.Mode {
        guard enabled else { return .off }
        lock.lock(); defer { lock.unlock() }
        if let account = account, let (policy, expiry) = policies[account.lowercased()], expiry > Date(), policy.mode != .default { return policy.mode }
        return defaultMode
    }
    static func rule(account: String?) -> String {
        lock.lock(); defer { lock.unlock() }
        guard let account = account, let (policy, expiry) = policies[account.lowercased()], expiry > Date() else { return "default" }
        return policy.rule
    }
    static func configureRemote(accounts provider: @escaping () -> [String]) {
        accounts = provider
        refreshPolicy()
        guard timer == nil else { return }
        let poll = DispatchSource.makeTimerSource(queue: .main)
        poll.schedule(deadline: .now() + 60, repeating: 60)
        poll.setEventHandler { refreshPolicy() }
        timer = poll; poll.resume()
    }
    static func refreshPolicy() {
        guard enabled else { return }
        lock.lock()
        guard Date().timeIntervalSince(lastRefresh) >= 30 else { lock.unlock(); return }
        lastRefresh = Date(); lock.unlock()
        for account in Set(accounts().map { $0.lowercased() }) {
            lock.lock(); let inserted = refreshing.insert(account).inserted; lock.unlock()
            guard inserted else { continue }
            var request = URLRequest(url: endpoint); request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["jid": account])
            request.timeoutInterval = 10
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil; config.urlCache = nil; config.urlCredentialStorage = nil
            let session = URLSession(configuration: config, delegate: DiagnosticPolicyRedirectBlocker(), delegateQueue: nil)
            session.dataTask(with: request) { data, response, error in
                defer { session.finishTasksAndInvalidate() }
                lock.lock(); refreshing.remove(account); lock.unlock()
                guard error == nil, let response = response as? HTTPURLResponse,
                      response.statusCode == 200, response.url?.scheme == "https", response.url?.host == "xmpp.de",
                      let data = data, data.count <= 4096,
                      let policy = try? JSONDecoder().decode(CallDiagnosticPolicy.self, from: data),
                      CallDiagnosticPolicy.validIdentifier(policy.rule), policy.revision.count == 64,
                      policy.revision.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return }
                lock.lock(); policies[account] = (policy, Date().addingTimeInterval(900)); lock.unlock()
            }.resume()
        }
    }
    static func start() {
        guard enabled else { return }
        lock.lock(); let shouldStart = !started; started = true; lock.unlock()
        if shouldStart { SentrySDK.start { configure($0) } }
    }

    static func progress(_ stage: CallDiagnosticTrace.Stage, trace: CallDiagnosticTrace, sequence: Int) {
        lock.lock(); let ready = started; lock.unlock()
        guard ready, mode(account: trace.account) == .verbose, sequence <= 400 else { return }
        let event = Event(level: .info)
        event.logger = "blabber.calls"
        event.tags = ["call_stage": stage.rawValue, "diagnostic_mode": "verbose", "client_id": clientID, "policy_rule": rule(account: trace.account)]
        event.message = SentryMessage(formatted: "Blabber call stage: " + stage.rawValue)
        event.fingerprint = ["blabber-call-stage", stage.rawValue]
        event.extra = ["call": trace.payload, "sequence": sequence]
        SentrySDK.capture(event: event)
    }

    static func configure(_ options: Options) {
        options.dsn = dsn
        options.environment = defaultMode == .verbose ? "ios-beta" : "ios"
        let info = Bundle.main.infoDictionary ?? [:]
        options.releaseName = "de.xmpp.siskin@\(info["CFBundleShortVersionString"] ?? "unknown")"
        options.dist = info["CFBundleVersion"] as? String
        options.sendDefaultPii = false
        options.enableAutoBreadcrumbTracking = false
        options.enableNetworkBreadcrumbs = false
        options.enableNetworkTracking = false
        options.enableCaptureFailedRequests = false
        options.enableSwizzling = false
        options.enableAutoPerformanceTracing = false
        options.enableAutoSessionTracking = false
        options.enableAppHangTracking = false
        options.enableWatchdogTerminationTracking = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false
        #if canImport(UIKit)
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        options.sessionReplay.sessionSampleRate = 0
        options.sessionReplay.onErrorSampleRate = 0
        #endif
        options.experimental.enableLogs = false
        // The iOS-13-compatible SDK introspects crash memory internally.
        // Use explicit call events only; TestFlight retains Apple's crash reports.
        options.enableCrashHandler = false
        options.attachStacktrace = false
        options.maxBreadcrumbs = 0
        options.beforeBreadcrumb = { _ in nil }
        // Never opt into crash memory introspection or session replay.
        options.beforeSend = { event in enabled ? sanitize(event) : nil }
    }

    static func setEnabled(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: preferenceKey)
        if value { start(); refreshPolicy() } else { lock.lock(); started = false; lock.unlock(); SentrySDK.close() }
    }

    static func report(_ failure: CallDiagnosticTrace.Failure, trace: CallDiagnosticTrace) {
        guard mode(account: trace.account) != .off, trace.firstReport(of: failure) else { return }
        let event = Event(level: failure == .diagnosticTest || failure == .connectionSnapshot || failure == .callEnded ? .info : .error)
        event.logger = "blabber.calls"
        event.message = SentryMessage(formatted: "Blabber call: " + failure.rawValue)
        event.fingerprint = ["blabber-call", failure.rawValue]
        event.tags = ["call_failure": failure.rawValue, "diagnostic_mode": mode(account: trace.account).rawValue, "client_id": clientID, "policy_rule": rule(account: trace.account)]
        event.extra = ["call": trace.payload]
        SentrySDK.capture(event: event)
    }

    /// Rebuild an event rather than trusting ambient SDK scope or exception text.
    /// Keep only explicit call reports, never crash reasons,
    /// request URLs, UI breadcrumbs, user identities, or arbitrary context/extra.
    static func sanitize(_ source: Event) -> Event? {
        let manual = source.logger == "blabber.calls"
        guard manual else { return nil }
        let clean = Event(level: source.level)
        clean.eventId = source.eventId
        clean.timestamp = source.timestamp
        clean.releaseName = source.releaseName
        clean.dist = source.dist
        clean.environment = source.environment
        clean.platform = source.platform
        clean.sdk = source.sdk
        clean.context = [:]
        let contextKeys = ["os": ["name", "version", "build"],
                           "device": ["arch", "model", "family", "simulator"],
                           "app": ["app_identifier", "app_version", "app_build"]]
        for (key, allowed) in contextKeys {
            clean.context?[key] = source.context?[key]?.filter { allowed.contains($0.key) }
        }
        if manual {
            if let rawStage = source.tags?["call_stage"], let stage = CallDiagnosticTrace.Stage(rawValue: rawStage),
               source.tags?["diagnostic_mode"] == "verbose", let payload = source.extra?["call"] as? [String: Any],
               let safe = safePayload(payload), let sequence = source.extra?["sequence"] as? Int, (1...400).contains(sequence) {
                clean.logger = "blabber.calls"
                clean.message = SentryMessage(formatted: "Blabber call stage: " + stage.rawValue)
                clean.fingerprint = ["blabber-call-stage", stage.rawValue]
                clean.tags = ["call_stage": stage.rawValue, "diagnostic_mode": "verbose"]
                if let id = source.tags?["client_id"], UUID(uuidString: id) != nil { clean.tags?["client_id"] = id }
                if let rule = source.tags?["policy_rule"], CallDiagnosticPolicy.validIdentifier(rule) { clean.tags?["policy_rule"] = rule }
                clean.extra = ["call": safe, "sequence": sequence]
                return clean
            }
            guard let raw = source.tags?["call_failure"],
                  let failure = CallDiagnosticTrace.Failure(rawValue: raw),
                  let payload = source.extra?["call"] as? [String: Any],
                  let safe = safePayload(payload) else { return nil }
            clean.logger = "blabber.calls"
            clean.message = SentryMessage(formatted: "Blabber call: " + failure.rawValue)
            clean.fingerprint = ["blabber-call", failure.rawValue]
            clean.tags = ["call_failure": failure.rawValue]
            if let mode = source.tags?["diagnostic_mode"], ["normal", "verbose"].contains(mode) { clean.tags?["diagnostic_mode"] = mode }
            if let id = source.tags?["client_id"], UUID(uuidString: id) != nil { clean.tags?["client_id"] = id }
            if let rule = source.tags?["policy_rule"], CallDiagnosticPolicy.validIdentifier(rule) { clean.tags?["policy_rule"] = rule }
            clean.extra = ["call": safe]
        }
        return clean
    }

    static func safePayload(_ payload: [String: Any]) -> [String: Any]? {
        guard let id = payload["call_id"] as? String, UUID(uuidString: id) != nil,
              let direction = payload["direction"] as? String, ["incoming", "outgoing"].contains(direction),
              let media = payload["media"] as? String, ["audio", "audio_video"].contains(media),
              let steps = payload["steps"] as? [[String: Any]] else { return nil }
        let safeSteps: [[String: Any]] = steps.suffix(80).compactMap { step in
            guard let raw = step["stage"] as? String, let stage = CallDiagnosticTrace.Stage(rawValue: raw),
                  let elapsed = step["elapsed_ms"] as? Int else { return nil }
            var safe: [String: Any] = ["stage": stage.rawValue, "elapsed_ms": max(0, elapsed)]
            if let hints = step["error_hints"] as? [String] { safe["error_hints"] = hints.filter { CallDiagnosticTrace.errorHints.contains($0) } }
            for key in ["code", "count"] { if let value = step[key] as? Int { safe[key] = value } }
            return safe
        }
        return ["call_id": id, "direction": direction, "media": media, "steps": safeSteps]
    }
}

private final class DiagnosticPolicyRedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
