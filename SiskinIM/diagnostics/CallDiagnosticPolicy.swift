import Foundation

/// Remote settings contain only a mode and opaque rule identifier, not a list
/// of accounts. The configuration file itself is never served to clients.
struct CallDiagnosticPolicy: Decodable {
    enum Mode: String, Decodable { case `default`, normal, verbose, off }
    let mode: Mode
    let rule: String
    let revision: String
    static func defaultMode(receipt: URL?, debug: Bool = false) -> Mode {
        debug || receipt?.lastPathComponent == "sandboxReceipt" ? .verbose : .normal
    }
    static func validIdentifier(_ value: String) -> Bool {
        value == "global" || value == "default" || (value.count == 64 && value.allSatisfy { $0.isHexDigit && $0.isASCII })
    }
}
