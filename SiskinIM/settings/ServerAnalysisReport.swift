import Foundation

/// A report contains observations, never credentials, tokens or raw stanzas.
/// A successful discovery reply proves an advertisement, not end-to-end delivery.
struct ServerAnalysisReport {
    enum Status: String {
        case verified, advertised, limited, unavailable, unknown

        var title: String {
            switch self {
            case .verified: return NSLocalizedString("Verified", comment: "server check status")
            case .advertised: return NSLocalizedString("Advertised by server", comment: "server check status")
            case .limited: return NSLocalizedString("Limited", comment: "server check status")
            case .unavailable: return NSLocalizedString("Unavailable", comment: "server check status")
            case .unknown: return NSLocalizedString("Not verified", comment: "server check status")
            }
        }
    }

    struct Item {
        let id: String
        let title: String
        let status: Status
        let detail: String
        let protocols: [String]

        /// The everyday purpose, and the consequence when a requirement is missing.
        var explanation: String {
            let missing = status == .unavailable || status == .limited
            let text: String
            switch id {
            case "connection": text = missing ? "Without a secure connection, Blabber cannot safely connect to this server." : "Protects the connection between your iPhone and the server."
            case "login": text = missing ? "Without signing in, you cannot send or receive messages with this account." : "Lets Blabber use your account to send and receive messages."
            case "app": text = missing ? "This Blabber version cannot use this server for a regular account yet." : "Checks whether this Blabber version can use accounts on this server."
            case "archive": text = missing ? "Older messages cannot be retrieved from this server after reinstalling Blabber or on a new device." : "Retrieves older messages from the server, including on a new device."
            case "carbons": text = missing ? "Messages from your other signed-in devices will not be copied live to this iPhone through the server." : "Keeps current conversations in sync while you use several devices."
            case "stream": text = missing ? "After a brief network interruption, Blabber must reconnect instead of resuming the previous connection." : "Helps resume your connection after brief network interruptions."
            case "push": text = missing ? "Notifications for messages and incoming calls may be unavailable or unreliable while Blabber is in the background." : "Notifies your iPhone about messages and calls while Blabber is in the background."
            case "uploads": text = missing ? "You cannot send photos, videos or files through this server's upload service." : "Uploads photos, videos and files so you can share them in chats."
            case "groups": text = "Lets you chat with several people in a room. Rooms hosted on other servers may also be usable."
            case "keys": text = missing ? "Automatic encryption-key exchange and publishing your profile may be limited. Manually imported OpenPGP keys can still be used." : "Provides server storage for encryption keys and your public profile. Usable encryption also depends on your contacts' apps and keys."
            case "call-history": text = missing ? "Call history cannot be kept in the account's private server storage for your other devices." : "Keeps call history and deletions available across your Blabber devices. Private server permissions must be checked separately."
            case "bookmarks": text = "Keeps saved group chats available across your devices."
            case "calls": text = "Helps audio and video calls connect across different networks. Calls also depend on your contact's app and network."
            default: text = detail
            }
            return NSLocalizedString(text, comment: "server feature purpose and impact")
        }
    }

    enum FeatureGroup: CaseIterable {
        case attention, unknown, supported

        var title: String {
            switch self {
            case .attention: return NSLocalizedString("Missing or limited features", comment: "server feature group")
            case .unknown: return NSLocalizedString("Not yet assessed", comment: "server feature group")
            case .supported: return NSLocalizedString("Supported features", comment: "server feature group")
            }
        }

        func contains(_ status: Status) -> Bool {
            switch self {
            case .attention: return status == .unavailable || status == .limited
            case .unknown: return status == .unknown
            case .supported: return status == .verified || status == .advertised
            }
        }
    }

    var featureGroups: [(group: FeatureGroup, items: [Item])] {
        let evaluated = items
        return FeatureGroup.allCases.compactMap { group in
            let matches = evaluated.filter { group.contains($0.status) }
            return matches.isEmpty ? nil : (group: group, items: matches)
        }
    }

    var summary: String {
        let evaluated = items
        let supported = evaluated.filter { FeatureGroup.supported.contains($0.status) }.count
        let missing = evaluated.filter { $0.status == .unavailable }
        let limited = evaluated.filter { $0.status == .limited }
        let unknown = evaluated.filter { $0.status == .unknown }.count
        var lines = [String.localizedStringWithFormat(NSLocalizedString("%ld of %ld checks show server support.", comment: "server compatibility summary"), supported, evaluated.count)]
        if !missing.isEmpty {
            lines.append(String.localizedStringWithFormat(NSLocalizedString("Not available: %@", comment: "server compatibility summary"), missing.map { $0.title }.joined(separator: ", ")))
        }
        if !limited.isEmpty {
            lines.append(String.localizedStringWithFormat(NSLocalizedString("Limited: %@", comment: "server compatibility summary"), limited.map { $0.title }.joined(separator: ", ")))
        }
        if unknown > 0 {
            lines.append(String.localizedStringWithFormat(NSLocalizedString("%ld checks are still unverified. Missing answers do not prove missing support.", comment: "server compatibility summary"), unknown))
        }
        if authenticated != true, let problem = authenticationProblem { lines.append(problem) }
        return lines.joined(separator: "\n\n")
    }

    struct Target: Equatable {
        let domain: String
        let account: String?

        init?(_ input: String) {
            let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, !value.contains(where: { $0.isWhitespace }),
                  !value.contains("/"), !value.contains(":"), !value.contains("?"),
                  !value.contains("#") else { return nil }
            let parts = value.split(separator: "@", omittingEmptySubsequences: false)
            guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty }),
                  let host = URL(string: "https://" + String(parts.last!))?.host?.lowercased(),
                  host.count <= 253, host.contains(".") else { return nil }
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.allSatisfy({ label in
                !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                    && label.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || $0 == 45 })
            }) else { return nil }
            domain = host
            account = parts.count == 2 ? String(parts[0]) + "@" + host : nil
        }
    }

    struct Service {
        let jid: String
        let features: Set<String>
        var groupChat = false
        var maximumUploadBytes: Int64?
    }

    let target: Target
    let date = Date()
    let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    let appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    var secureConnection: Bool?
    var connectionProblem: String?
    var authenticated: Bool?
    var authenticationProblem: String?
    var streamFeaturesKnown = false
    var streamFeatures = Set<String>()
    // nil means no successful, correctly scoped reply; [] means advertised absent.
    var serverFeatures: Set<String>?
    var accountFeatures: Set<String>?
    var accountPEP: Bool?
    var services: [Service] = []
    var serviceListComplete = false
    var turnServices: Int?
    var completed = false
    var cancelled = false
    var timedOut = false
    var appAllowsAccount = false

    var items: [Item] {
        let waiting = NSLocalizedString(authenticated == true ? "No usable discovery reply was received. This does not prove that the feature is unsupported." : "Sign in for this check. A missing reply does not mean that the feature is unsupported.", comment: "server check explanation")
        func item(_ id: String, _ title: String, _ status: Status, _ detail: String, _ protocols: [String] = []) -> Item {
            Item(id: id, title: NSLocalizedString(title, comment: "server check feature"), status: status, detail: detail, protocols: protocols)
        }
        func feature(_ id: String, _ title: String, _ source: Set<String>?, _ names: [String], _ protocols: [String]) -> Item {
            guard let source = source else { return item(id, title, .unknown, waiting, protocols) }
            let found = names.contains(where: source.contains)
            return item(id, title, found ? .advertised : .unavailable,
                        NSLocalizedString(found ? "Advertised for this account. Actual use has not been tested." : "Not advertised in the successful discovery reply.", comment: "server check evidence"), protocols)
        }
        var result = [
            item("connection", "Connection and certificate", secureConnection == true ? .verified : (secureConnection == false ? .unavailable : .unknown),
                 connectionProblem ?? NSLocalizedString(secureConnection == true ? "A TLS-protected XMPP stream was established with a valid server certificate." : "No verified XMPP connection yet.", comment: "server check transport")),
            item("login", "Account login", authenticated == true ? .verified : (authenticated == false ? .unavailable : .unknown),
                 authenticationProblem ?? NSLocalizedString(authenticated == true ? "The test account signed in successfully. It has not been saved in Blabber." : "Optional: enter an existing XMPP account and its password to check account features.", comment: "server check login")),
            item("app", "Use in this Blabber version", appAllowsAccount ? .advertised : .limited,
                 NSLocalizedString(appAllowsAccount ? "This account domain is supported by this Blabber build." : "You can analyse this server. Adding external accounts for regular use is not enabled in this Blabber build yet.", comment: "server check app policy")),
            feature("archive", "Message history", accountFeatures, ["urn:xmpp:mam:2", "urn:xmpp:mam:1"], ["XEP-0313"]),
            feature("carbons", "Messages on multiple devices", serverFeatures, ["urn:xmpp:carbons:2"], ["XEP-0280"]),
            item("stream", "Connection resumption", streamFeatures.contains("urn:xmpp:sm:3") ? .advertised : (authenticated == true && streamFeaturesKnown ? .unavailable : .unknown),
                 NSLocalizedString(streamFeatures.contains("urn:xmpp:sm:3") ? "Stream management is advertised. Resuming a lost connection has not been tested." : "Stream management has not been observed on an authenticated stream.", comment: "server check stream management"), ["XEP-0198"])
        ]
        let push = accountFeatures?.contains("urn:xmpp:push:0")
        let encryptedPush = accountFeatures?.contains("tigase:push:encrypt:0") == true
        let priorityPush = accountFeatures?.contains("tigase:push:priority:0") == true
        let aesPush = accountFeatures?.contains("tigase:push:encrypt:aes-128-gcm") == true
        let callPush = accountFeatures?.contains("tigase:push:jingle:0") == true
        let pushDetail: String
        let pushStatus: Status
        if target.domain.lowercased() != "xmpp.de" { pushStatus = .unavailable; pushDetail = NSLocalizedString("Blabber's push service currently accepts only XMPP.de accounts. Background messages and calls are unavailable for this account through that service.", comment: "server check push") }
        else if push == nil { pushStatus = .unknown; pushDetail = waiting }
        else if push == false { pushStatus = .unavailable; pushDetail = NSLocalizedString("Push is not advertised for this account. Background delivery cannot be confirmed.", comment: "server check push") }
        else if !encryptedPush || !priorityPush || !aesPush || !callPush { pushStatus = .limited; pushDetail = NSLocalizedString("Standard push is advertised, but extensions used by Blabber are missing. Background messages and calls have not been verified.", comment: "server check push") }
        else { pushStatus = .advertised; pushDetail = NSLocalizedString("Push and Blabber's encryption and priority extensions are advertised. This check does not send notifications or prove delivery to a locked iPhone.", comment: "server check push") }
        result.append(item("push", "Background messages and calls", pushStatus, pushDetail, ["XEP-0357"]))

        let uploads = services.filter { $0.features.contains("urn:xmpp:http:upload:0") }
        let uploadDetail: String
        if !uploads.isEmpty {
            if let bytes = uploads.compactMap({ $0.maximumUploadBytes }).max() {
                uploadDetail = String.localizedStringWithFormat(NSLocalizedString("Upload service found; advertised file limit: %@. No file was uploaded.", comment: "server check uploads"), ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            } else { uploadDetail = NSLocalizedString("Upload service found. Its file limit is unknown; no file was uploaded.", comment: "server check uploads") }
        } else { uploadDetail = NSLocalizedString("No upload service has been confirmed. Failed or incomplete service queries remain unverified.", comment: "server check uploads") }
        result.append(item("uploads", "Photos, videos and files", uploads.isEmpty ? (serviceListComplete ? .unavailable : .unknown) : .advertised, uploadDetail, ["XEP-0363"]))
        let groups = services.contains { $0.groupChat || $0.features.contains("http://jabber.org/protocol/muc") }
        result.append(item("groups", "Group chats", groups ? .advertised : .unknown,
                           NSLocalizedString(groups ? "A group-chat service was discovered. Access to individual rooms has not been tested." : "No local group-chat service confirmed. Rooms on other domains may still be usable.", comment: "server check groups"), ["XEP-0045"]))
        let pep = accountPEP
        result.append(item("keys", "OMEMO, OpenPGP and profile", pep == true ? .advertised : (pep == false ? .limited : .unknown),
                           NSLocalizedString(pep == true ? "Personal event publishing (PEP) is advertised. Key availability, permissions, protocol versions and the peer's client must be checked separately." : "PEP has not been confirmed. Automatic key exchange and profile publishing may be limited; manual classic OpenPGP is a separate capability.", comment: "server check PEP"), ["XEP-0163", "XEP-0384", "XEP-0373", "XEP-0374"]))
        result.append(item("call-history", "Call history on multiple devices", pep == false ? .unavailable : .unknown,
                           NSLocalizedString("Private persistent storage is checked when synchronizing the call list. PEP advertising alone does not prove the required privacy and retention settings.", comment: "server check call history"), ["XEP-0223", "XEP-0060"]))
        let bookmarks = accountFeatures?.contains(where: { ["urn:xmpp:bookmarks:1#compat", "urn:xmpp:bookmarks:1#compat-pep", "storage:bookmarks"].contains($0) }) == true
        result.append(item("bookmarks", "Bookmark synchronisation", bookmarks ? .advertised : .unknown,
                           NSLocalizedString(bookmarks ? "Bookmark support is advertised. Publishing and synchronisation have not been tested." : "Bookmark support is unverified. Older private-storage bookmarks are not reliably advertised by discovery.", comment: "server check bookmarks"), ["XEP-0402", "XEP-0048"]))
        result.append(item("calls", "Audio and video calls", (turnServices ?? 0) > 0 ? .advertised : .unknown,
                           NSLocalizedString((turnServices ?? 0) > 0 ? "A TURN relay was advertised. Relay reachability, media flow and the peer's client have not been tested." : "No TURN relay confirmed. Calls may work on some networks, but reliability cannot be assessed yet.", comment: "server check calls"), ["XEP-0215"]))
        return result
    }

    var text: String {
        var lines = ["Blabber \(appVersion) (\(appBuild)) — " + NSLocalizedString("Server compatibility", comment: "server check title"), target.domain,
                     DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)]
        if timedOut { lines.append(NSLocalizedString("The check timed out. Unanswered checks are not proof of missing server support.", comment: "server check timeout")) }
        if cancelled { lines.append(NSLocalizedString("Check cancelled. The report contains partial results.", comment: "server check cancellation")) }
        lines.append(summary)
        for item in items { lines.append("\n\(item.title): \(item.status.title)\n\(item.explanation)\n\(item.detail)\n\(item.protocols.joined(separator: ", "))") }
        // Technical detail is deliberately opt-in through the share action.
        for (scope, features) in [("Server", serverFeatures), ("Account", accountFeatures)] {
            if let features = features {
                lines.append("\n\(scope) disco#info:\n" + features.sorted().prefix(128).joined(separator: "\n"))
            }
        }
        return lines.joined(separator: "\n")
    }
}
