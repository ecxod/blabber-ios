import Foundation

@main
struct ServerAnalysisReportTests {
    static func main() {
        typealias Report = ServerAnalysisReport
        for invalid in ["", "user@", "@jabber.de", "a@b@jabber.de", "https://jabber.de", "jabber.de/a", "jabber.de:5222", "jabber.de?x=1", "jabber..de", "-jabber.de", "jabber-.de", "jabber.de.", "jabber de"] {
            precondition(Report.Target(invalid) == nil, invalid)
        }
        let target = Report.Target(" User@JABBER.DE \n")!
        precondition(target.domain == "jabber.de" && target.account == "User@jabber.de")
        precondition(Report.Target("jabber.de")!.account == nil)
        func row(_ report: Report, _ id: String) -> Report.Item { report.items.first { $0.id == id }! }
        var report = Report(target: target)
        precondition(row(report, "push").status == .unknown)
        precondition(row(report, "archive").status == .unknown)
        precondition(row(report, "uploads").status == .unknown)
        // Server-level push is NOT evidence that a specific account supports push.
        report.serverFeatures = ["urn:xmpp:push:0", "urn:xmpp:carbons:2"]
        precondition(row(report, "push").status == .unknown)
        precondition(row(report, "carbons").status == .advertised)
        report.accountFeatures = []
        precondition(row(report, "push").status == .unavailable)
        precondition(row(report, "archive").status == .unavailable)
        precondition(row(report, "bookmarks").status == .unknown, "Legacy bookmarks must not be rejected based on absent disco features")
        report.accountFeatures = ["urn:xmpp:push:0", "urn:xmpp:mam:2"]
        precondition(row(report, "push").status == .limited, "Foreign accounts are not accepted by our gateway")
        precondition(row(report, "archive").status == .advertised)
        report.appAllowsAccount = true
        precondition(row(report, "push").status == .limited, "Base XEP-0357 alone is insufficient for our gateway")
        report.accountFeatures?.formUnion(["tigase:push:encrypt:0", "tigase:push:priority:0", "tigase:push:encrypt:aes-128-gcm", "tigase:push:jingle:0"])
        precondition(row(report, "push").status == .advertised)
        precondition(row(report, "push").status != .verified, "Advertised push must never be shown as proven device delivery")
        report.accountPEP = true
        precondition(row(report, "keys").status == .advertised, "PEP does not prove the peer has usable keys")
        report.turnServices = 1
        precondition(row(report, "calls").status == .advertised, "A TURN listing does not prove call connectivity")
        report.services = [.init(jid: "upload.jabber.de", features: ["urn:xmpp:http:upload:0"], maximumUploadBytes: 123456)]
        precondition(row(report, "uploads").status == .advertised)
        report.services = []
        precondition(row(report, "uploads").status == .unknown, "Incomplete service queries must not be classified as unsupported")
        report.serviceListComplete = true
        precondition(row(report, "uploads").status == .unavailable)
        precondition(row(report, "groups").status == .unknown, "No local MUC does not forbid joining remote rooms")
        report.secureConnection = true
        report.authenticated = true
        precondition(row(report, "connection").status == .verified && row(report, "login").status == .verified)
        report.timedOut = true
        report.cancelled = true
        precondition(!report.text.contains("User@"), "Share only the server domain, not the account identifier")
        print("Server analysis report checks passed: query scopes, unknown/absent distinction, advertised/verified distinction and deployment boundaries.")
    }
}
