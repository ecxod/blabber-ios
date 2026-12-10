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
        precondition(Report.Target("user@localhost")?.domain == "localhost", "Manual internal servers may use a single DNS label")
        func row(_ report: Report, _ id: String) -> Report.Item { report.items.first { $0.id == id }! }
        var report = Report(target: Report.Target("User@xmpp.de")!)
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
        precondition(row(report, "push").status == .limited, "Standard push lacks Blabber extensions")
        precondition(row(report, "archive").status == .advertised)
        report.appAllowsAccount = true
        precondition(row(report, "push").status == .limited, "Base XEP-0357 alone is insufficient for our gateway")
        report.accountFeatures?.formUnion(["tigase:push:encrypt:0", "tigase:push:priority:0", "tigase:push:encrypt:aes-128-gcm", "tigase:push:jingle:0"])
        precondition(row(report, "push").status == .advertised)
        var foreign = Report(target: target)
        foreign.appAllowsAccount = true; foreign.accountFeatures = report.accountFeatures
        precondition(row(foreign, "push").status == .unavailable, "Foreign login support must never claim access to our deployed APNs gateway")
        var own = Report(target: Report.Target("user@xmpp.de")!)
        own.appAllowsAccount = true; own.accountFeatures = report.accountFeatures
        precondition(row(own, "push").status == .advertised)
        precondition(row(own, "push").status != .verified, "Advertised push must never be shown as proven device delivery")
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
        precondition(row(report, "stream").status == .unknown, "A missing stream snapshot must not mark resumption unsupported")
        report.streamFeaturesKnown = true
        precondition(row(report, "stream").status == .unavailable)
        report.streamFeatures.insert("urn:xmpp:sm:3")
        precondition(row(report, "stream").status == .advertised)

        let groups = report.featureGroups
        precondition(groups.first?.group == .attention, "Show missing requirements before successful checks")
        precondition(groups.last?.group == .supported)
        let grouped = groups.flatMap { $0.items }
        precondition(Set(grouped.map { $0.id }).count == report.items.count, "Every feature appears exactly once")
        precondition(grouped.count == report.items.count)
        for group in groups {
            precondition(!group.items.isEmpty)
            precondition(group.items.allSatisfy { group.group.contains($0.status) })
        }
        precondition(report.summary.contains("Photos, videos and files"), "Summary names the feature that will not work")
        precondition(!report.summary.contains("XEP-"), "The summary must be readable without protocol knowledge")
        precondition(row(report, "uploads").explanation.contains("cannot send"))
        precondition(row(report, "archive").explanation.contains("Retrieves"))
        let incomplete = Report(target: target)
        precondition(incomplete.featureGroups.contains { $0.group == .unknown })
        precondition(incomplete.summary.contains("unverified"), "An incomplete check must not imply full compatibility")
        var offline = incomplete
        offline.authenticationProblem = "Connect this account and check again."
        precondition(offline.summary.contains(offline.authenticationProblem!), "Offline accounts need a visible retry instruction")
        precondition(report.text.contains(report.summary))
        report.timedOut = true
        report.cancelled = true
        precondition(!report.text.contains("User@"), "Share only the server domain, not the account identifier")
        print("Server analysis report checks passed: query scopes, unknown/absent distinction, advertised/verified distinction and deployment boundaries.")
    }
}
