import Foundation

/// Version 7.5 ships without a telemetry SDK, ingestion URL, installation ID,
/// remote configuration polling or any ability to enable call reporting.
/// Keep the call sites as no-ops so local call lifecycle handling is unchanged.
enum CallDiagnostics {
    static let enabled = false
    static let defaultMode = CallDiagnosticPolicy.Mode.off
    static func mode(account: String?) -> CallDiagnosticPolicy.Mode { .off }
    static func start() {}
    static func configureRemote(accounts: @escaping () -> [String]) {}
    static func refreshPolicy() {}
    static func setEnabled(_ value: Bool) {}
    static func progress(_ stage: CallDiagnosticTrace.Stage, trace: CallDiagnosticTrace, sequence: Int) {}
    static func report(_ failure: CallDiagnosticTrace.Failure, trace: CallDiagnosticTrace) {}
}
