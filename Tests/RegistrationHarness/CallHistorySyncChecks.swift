import Foundation
import Martin
import Combine

// Application boundaries for the native protocol regression; no real accounts or sockets.
protocol XmppServiceExtension { func register(for client: XMPPClient, cancellables: inout Set<AnyCancellable>) }
enum AccountManager {
    static var installed = Set<BareJID>()
    static func getAccount(for account: BareJID) -> BareJID? { installed.contains(account) ? account : nil }
}
final class XmppService {
    static let instance = XmppService()
    var clients = [BareJID: XMPPClient]()
    func getClient(for account: BareJID) -> XMPPClient? { clients[account] }
}

enum CallHistorySyncChecks {
    static func run() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let account = BareJID("synthetic@xmpp.de")
        AccountManager.installed.insert(account)
        defer { AccountManager.installed.remove(account); XmppService.instance.clients.removeValue(forKey: account) }
        for (index, variant) in ["open", "nonpersistent", "small", "foreign-member", "bounded", "implicit-owner", "safe"].enumerated() {
            let store = CallHistoryStore(file: folder.appendingPathComponent("\(index).json"))
            store.missed(account: account.stringValue, peer: "synthetic-peer@example.org", sessionID: "synthetic", video: false, at: Date())
            let writer = HistoryWriter(variant: variant, account: account)
            let client = HistoryClient(eventBus: nil)
            client.connectionConfiguration.userJid = account
            client.writer = writer
            XmppService.instance.clients[account] = client
            let service = CallHistorySync(store: store)
            service.connectionChanged(client: client, state: .connected())
            let deadline = Date().addingTimeInterval(5)
            while !writer.finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            // Unsafe configurations stop before the affiliations/publish steps.
            if !["safe", "implicit-owner"].contains(variant) {
                let stop = Date().addingTimeInterval(0.1)
                while Date() < stop { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                precondition(writer.published == 0 && !store.pendingRecords(account: account.stringValue).isEmpty, "Unsafe PEP node received private call data: \(variant)")
            } else {
                while !store.pendingRecords(account: account.stringValue).isEmpty && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                precondition(writer.published == 1 && store.pendingRecords(account: account.stringValue).isEmpty, "Safe private node did not receive/acknowledge the queued record")
            }
            service.connectionChanged(client: client, state: .disconnected())
        }
        print("Private call history protocol PASS: open access, nonpersistent storage, limited retention and foreign members block publication; owner-only storage drains the durable queue.")
    }
}
private final class HistoryClient: XMPPClient {
    override var isConnected: Bool { true }
}
private final class HistoryWriter: PacketWriter {
    let variant: String
    let account: BareJID
    private let lock = NSLock()
    private var publications = 0
    private var stopped = false
    var published: Int { lock.lock(); defer { lock.unlock() }; return publications }
    var finished: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    init(variant: String, account: BareJID) { self.variant = variant; self.account = account }
    func write(_ stanza: Stanza, writeCompleted: ((Result<Void, XMPPError>) -> Void)?) { fatalError("No non-IQ traffic is allowed") }
    func write<Failure: Error>(_ iq: Iq, timeout: TimeInterval, errorDecoder: @escaping PacketErrorDecoder<Failure>, completionHandler: ((Result<Iq, Failure>) -> Void)?) {
        let result = Iq(); result.type = .result; result.from = JID(account)
        let node = CallHistoryModule.ID
        if let pubsub = iq.findChild(name: "pubsub", xmlns: "http://jabber.org/protocol/pubsub#owner") {
            if pubsub.findChild(name: "configure") != nil {
                let access = variant == "open" ? "open" : "whitelist"
                let persist = variant == "nonpersistent" ? "false" : "true"
                let count = variant == "small" ? "1" : "max"
                let range = variant == "bounded" ? "<validate xmlns='http://jabber.org/protocol/xdata-validate'><range max='1'/></validate>" : ""
                result.addChild(Element.from(string: "<pubsub xmlns='http://jabber.org/protocol/pubsub#owner'><configure node='\(node)'><x xmlns='jabber:x:data' type='form'><field var='pubsub#access_model'><value>\(access)</value></field><field var='pubsub#publish_model'><value>publishers</value></field><field var='pubsub#persist_items'><value>\(persist)</value></field><field var='pubsub#max_items'><value>\(count)</value>\(range)</field></x></configure></pubsub>")!)
                if variant != "safe" && variant != "foreign-member" { lock.lock(); stopped = true; lock.unlock() }
            } else {
                let member = variant == "foreign-member" ? "<affiliation jid='outsider@example.org' affiliation='member'/>" : ""
                let owner = variant == "implicit-owner" ? "" : "<affiliation jid='\(account.stringValue)' affiliation='owner'/>"
                result.addChild(Element.from(string: "<pubsub xmlns='http://jabber.org/protocol/pubsub#owner'><affiliations node='\(node)'>\(owner)\(member)</affiliations></pubsub>")!)
                if variant == "foreign-member" { lock.lock(); stopped = true; lock.unlock() }
            }
        } else if let pubsub = iq.findChild(name: "pubsub", xmlns: "http://jabber.org/protocol/pubsub") {
            if let publish = pubsub.findChild(name: "publish") {
                precondition(publish.getAttribute("node") == node)
                precondition(pubsub.findChild(name: "publish-options") != nil)
                lock.lock(); publications += 1; stopped = true; lock.unlock()
            } else if pubsub.findChild(name: "items") != nil {
                result.addChild(Element.from(string: "<pubsub xmlns='http://jabber.org/protocol/pubsub'><items node='\(node)'/></pubsub>")!)
            } else { precondition(pubsub.findChild(name: "create") != nil) }
        } else { fatalError("Unexpected IQ namespace") }
        completionHandler?(.success(result))
    }
}
