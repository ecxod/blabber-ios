import Foundation
import Sentry

enum CallDiagnostics {
    // Public ingestion key, not an administrative API token. This endpoint is
    // Christian's own GlitchTip instance; chat networking keeps its existing policy.
    static let dsn = "https://641ce83ef5bc4312991d52546e10b840@sentry.zp1.net/47"
    static let preferenceKey = "blabberCallDiagnosticsEnabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true }

    static func start() {
        guard enabled else { return }
        SentrySDK.start { configure($0) }
    }

    static func configure(_ options: Options) {
        options.dsn = dsn
        options.environment = "ios-beta"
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
        if value { start() } else { SentrySDK.close() }
    }

    static func report(_ failure: CallDiagnosticTrace.Failure, trace: CallDiagnosticTrace) {
        guard enabled, trace.firstReport(of: failure) else { return }
        let event = Event(level: failure == .diagnosticTest || failure == .connectionSnapshot ? .info : .error)
        event.logger = "blabber.calls"
        event.message = SentryMessage(formatted: "Blabber call: " + failure.rawValue)
        event.fingerprint = ["blabber-call", failure.rawValue]
        event.tags = ["call_failure": failure.rawValue]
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
            guard let raw = source.tags?["call_failure"],
                  let failure = CallDiagnosticTrace.Failure(rawValue: raw),
                  let payload = source.extra?["call"] as? [String: Any],
                  let safe = safePayload(payload) else { return nil }
            clean.logger = "blabber.calls"
            clean.message = SentryMessage(formatted: "Blabber call: " + failure.rawValue)
            clean.fingerprint = ["blabber-call", failure.rawValue]
            clean.tags = ["call_failure": failure.rawValue]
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
            for key in ["code", "count"] { if let value = step[key] as? Int { safe[key] = value } }
            return safe
        }
        return ["call_id": id, "direction": direction, "media": media, "steps": safeSteps]
    }
}
