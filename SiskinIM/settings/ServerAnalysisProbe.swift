import Foundation
import Combine
import Security
import Martin
#if canImport(Shared)
import Shared
#endif

/// No presence, messages, roster changes, uploads, push registration or PEP writes.
/// Uses a separate short-lived client, or borrows the selected account for read-only discovery.
final class ServerAnalysisProbe {
    @Published private(set) var report: ServerAnalysisReport?
    @Published private(set) var isRunning = false
    private var client: XMPPClient?
    private var ownsClient = false
    private var subscriptions = Set<AnyCancellable>()
    private var stopSubscription: AnyCancellable?
    private var deadline: DispatchWorkItem?
    private var generation = UUID()
    private var pending = 0
    private var discoveryStarted = false

    /// Also used by the native regression harness with a non-network TLS provider.
    static func makeClient(target: ServerAnalysisReport.Target, password: String,
                           tlsProvider: NetworkProcessorProvider,
                           endpoint: SocketConnectorNetwork.Endpoint? = nil, resource: String? = nil,
                           transportReady: @escaping (Bool) -> Void) -> XMPPClient {
        let client = XMPPClient()
        let authenticate = !password.isEmpty && target.account != nil
        let auth = AnalysisAuthModule(authenticate: authenticate, transportReady: transportReady)
        client.modulesManager.register(StreamFeaturesModule())
        client.modulesManager.register(auth)
        client.modulesManager.register(SaslModule())
        client.modulesManager.register(ResourceBinderModule())
        client.modulesManager.register(SessionEstablishmentModule())
        client.connectionConfiguration.userJid = BareJID(target.account ?? target.domain)
        client.connectionConfiguration.resource = resource.map { String($0.prefix(128)) + "-check-" + UUID().uuidString } ?? "Blabber-analysis-" + UUID().uuidString
        client.connectionConfiguration.useSeeOtherHost = false
        client.connectionConfiguration.disableCompression = true
        client.connectionConfiguration.disableTLS = false
        if authenticate {
            client.connectionConfiguration.credentials = .password(password: password, authenticationName: nil, cache: nil)
        }
        client.connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self) { options in
            options.connectionDetails = endpoint // nil keeps DNS/SRV discovery and failover.
            options.connectionTimeout = 15
            options.dnsResolver = XMPPDNSSrvResolver(directTlsEnabled: true)
            options.sslCertificateValidation = .customValidator { trust in
                TLSServerTrust.evaluate(trust, hostname: target.domain)
            }
            options.networkProcessorProviders = [tlsProvider]
        }
        return client
    }

    func start(target: ServerAnalysisReport.Target, password: String, tlsProvider: NetworkProcessorProvider, endpoint: SocketConnectorNetwork.Endpoint? = nil, resource: String? = nil) {
        precondition(Thread.isMainThread)
        cancel()
        let run = UUID()
        generation = run
        pending = 0
        discoveryStarted = false
        report = ServerAnalysisReport(target: target)
        report?.appAllowsAccount = DeploymentPolicy.allowsAccount(localPart: target.account == nil ? "probe" : BareJID(target.account!).localPart, domain: target.domain)
        isRunning = true
        let authenticate = !password.isEmpty && target.account != nil
        let connection = Self.makeClient(target: target, password: authenticate ? password : "", tlsProvider: tlsProvider, endpoint: endpoint, resource: resource) { [weak self] secure in
            DispatchQueue.main.async {
                guard let self = self, self.accepts(run) else { return }
                self.report?.secureConnection = secure
                if !secure {
                    self.report?.connectionProblem = NSLocalizedString("The server did not establish TLS. No password was sent.", comment: "server check transport")
                    self.finish()
                } else if !authenticate { self.finish() }
            }
        }
        client = connection
        ownsClient = true
        connection.module(.streamFeatures).$streamFeatures.receive(on: DispatchQueue.main).sink { [weak self] features in
            guard let self = self, self.accepts(run), let element = features.element else { return }
            self.report?.streamFeaturesKnown = true
            if element.findChild(name: "sm", xmlns: "urn:xmpp:sm:3") != nil {
                self.report?.streamFeatures.insert("urn:xmpp:sm:3")
            }
        }.store(in: &subscriptions)
        connection.module(.auth).$state.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self = self, self.accepts(run) else { return }
            if case .error = state {
                self.report?.authenticated = false
                self.report?.authenticationProblem = NSLocalizedString("Sign-in failed. Check the account, password and any app-password requirements. Server features remain unverified.", comment: "server check login")
                self.finish()
            }
        }.store(in: &subscriptions)
        connection.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self = self, self.accepts(run) else { return }
            switch state {
            case .connected:
                guard !self.discoveryStarted else { return }
                self.discoveryStarted = true
                self.report?.authenticated = true
                self.discover(run: run)
            case .disconnected(let reason):
                if case .sslCertError = reason {
                    self.report?.secureConnection = false
                    self.report?.connectionProblem = NSLocalizedString("Server certificate validation failed. No certificate exception was accepted.", comment: "server check transport")
                } else if case .authenticationFailure = reason {
                    self.report?.authenticated = false
                    self.report?.authenticationProblem = NSLocalizedString("Sign-in failed. Check the account, password and any app-password requirements. Server features remain unverified.", comment: "server check login")
                } else {
                    self.report?.connectionProblem = NSLocalizedString("The connection ended before all checks completed. Unanswered checks remain unverified.", comment: "server check transport")
                }
                self.finish()
            default: break
            }
        }.store(in: &subscriptions)
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.accepts(run) else { return }
            self.report?.timedOut = true
            self.finish()
        }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 55, execute: timeout)
        connection.login()
    }

    /// Never logs in, changes credentials or disconnects the account's live connection.
    func start(account: BareJID, client connection: XMPPClient?) {
        precondition(Thread.isMainThread)
        reset()
        guard let target = ServerAnalysisReport.Target(account.stringValue) else { return }
        report = ServerAnalysisReport(target: target)
        report?.appAllowsAccount = DeploymentPolicy.allowsAccount(localPart: account.localPart, domain: account.domain)
        guard let connection = connection, connection.userBareJid == account, connection.isConnected else {
            report?.authenticationProblem = NSLocalizedString("Connect this account and check again. Its server features have not been queried yet.", comment: "server check offline")
            report?.completed = true
            return
        }
        let run = UUID()
        generation = run
        pending = 0
        client = connection
        ownsClient = false
        isRunning = true
        report?.authenticated = true
        report?.authenticationProblem = NSLocalizedString("The selected account is signed in. This check uses its existing connection.", comment: "server check account")
        if connection.connector?.activeFeatures.contains(.TLS) == true {
            report?.secureConnection = true
            report?.connectionProblem = NSLocalizedString("The check uses the account's existing TLS connection. Its certificate is not checked again here.", comment: "server check account")
        }
        if let element = connection.module(.streamFeatures).streamFeatures.element {
            report?.streamFeaturesKnown = true
            if element.findChild(name: "sm", xmlns: "urn:xmpp:sm:3") != nil {
                report?.streamFeatures.insert("urn:xmpp:sm:3")
            }
        }
        connection.$state.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self = self, self.accepts(run) else { return }
            if case .disconnected = state {
                self.report?.cancelled = true
                self.report?.connectionProblem = NSLocalizedString("The connection ended before all checks completed. Unanswered checks remain unverified.", comment: "server check transport")
                self.finish()
            }
        }.store(in: &subscriptions)
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.accepts(run) else { return }
            self.report?.timedOut = true
            self.finish()
        }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 55, execute: timeout)
        discover(run: run)
    }

    func cancel() {
        if isRunning && report?.completed != true { report?.cancelled = true }
        generation = UUID()
        deadline?.cancel()
        deadline = nil
        isRunning = false
        subscriptions.removeAll()
        if ownsClient, let connection = client {
            connection.connectionConfiguration.credentials = .none
            stopSubscription = connection.disconnect(true).sink(receiveCompletion: { _ in }, receiveValue: { _ in })
        }
        client = nil
        ownsClient = false
    }

    func reset() {
        cancel()
        report = nil
    }

    private func accepts(_ run: UUID) -> Bool { isRunning && generation == run }

    private func finish() {
        report?.completed = true
        cancel()
    }

    private func discover(run: UUID) {
        guard let target = report?.target else { return }
        query(to: target.domain, child: Element(name: "query", xmlns: "http://jabber.org/protocol/disco#info"), run: run) { [weak self] response in
            guard let self = self, let info = Self.info(response, jid: target.domain) else { return }
            self.report?.serverFeatures = info.features
            self.report?.services.append(info)
            let ext = info.features.contains("urn:xmpp:extdisco:2") ? "urn:xmpp:extdisco:2" : (info.features.contains("urn:xmpp:extdisco:1") ? "urn:xmpp:extdisco:1" : nil)
            if let ext = ext {
                self.query(to: target.domain, child: Element(name: "services", xmlns: ext), run: run) { [weak self] response in
                    guard let services = response?.findChild(name: "services", xmlns: ext) else { return }
                    // Retain only the count, never TURN usernames/passwords.
                    self?.report?.turnServices = services.mapChildren(transform: { $0 }).filter {
                        $0.name == "service" && ["turn", "turns"].contains($0.getAttribute("type") ?? "") && !($0.getAttribute("host") ?? "").isEmpty
                    }.count
                }
            }
        }
        if let account = target.account {
            let accountQuery = Element(name: "query", xmlns: "http://jabber.org/protocol/disco#info")
            query(to: account, child: accountQuery, run: run) { [weak self] response in
                guard let self = self, let info = Self.info(response, jid: account) else { return }
                guard let query = response?.findChild(name: "query", xmlns: "http://jabber.org/protocol/disco#info") else { return }
                self.report?.accountFeatures = info.features
                let accountChildren = query.mapChildren(transform: { $0 })
                self.report?.accountPEP = accountChildren.contains { child in
                    child.name == "identity" && child.getAttribute("category") == "pubsub" && child.getAttribute("type") == "pep"
                }
            }
        }
        query(to: target.domain, child: Element(name: "query", xmlns: "http://jabber.org/protocol/disco#items"), run: run) { [weak self] response in
            guard let self = self, let list = response?.findChild(name: "query", xmlns: "http://jabber.org/protocol/disco#items") else { return }
            // Only component domains; never enumerate rooms, users or arbitrary nodes.
            let entries = list.mapChildren(transform: { $0 }).filter { $0.name == "item" }
            let hasNodes = entries.contains { !($0.getAttribute("node") ?? "").isEmpty }
            let domains = Set(entries.filter { ($0.getAttribute("node") ?? "").isEmpty }.compactMap { $0.getAttribute("jid") }.filter {
                let jid = JID($0)
                return jid.localPart == nil && jid.resource == nil && jid.domain != target.domain
            }).sorted()
            let bounded = Array(domains.prefix(12))
            var remaining = bounded.count
            var complete = domains.count <= 12 && !hasNodes
            if remaining == 0 { self.report?.serviceListComplete = complete }
            for domain in bounded {
                self.query(to: domain, child: Element(name: "query", xmlns: "http://jabber.org/protocol/disco#info"), run: run) { [weak self] response in
                    guard let self = self else { return }
                    if let info = Self.info(response, jid: domain) { self.report?.services.append(info) }
                    else { complete = false }
                    remaining -= 1
                    if remaining == 0 { self.report?.serviceListComplete = complete }
                }
            }
        }
    }

    private func query(to jid: String, child: Element, run: UUID, completion: @escaping (Iq?) -> Void) {
        guard accepts(run), let client = client else { return }
        pending += 1
        let iq = Iq()
        iq.type = .get
        iq.to = JID(jid)
        iq.addChild(child)
        client.writer.write(iq, timeout: 8) { [weak self] (result: Result<Iq, XMPPError>) in
            DispatchQueue.main.async {
                guard let self = self, self.accepts(run) else { return }
                switch result {
                case .success(let response): completion(response)
                case .failure: completion(nil)
                }
                self.pending -= 1
                if self.pending == 0 { self.finish() }
            }
        }
    }

    static func info(_ iq: Iq?, jid: String) -> ServerAnalysisReport.Service? {
        guard let query = iq?.findChild(name: "query", xmlns: "http://jabber.org/protocol/disco#info") else { return nil }
        let children = query.mapChildren(transform: { $0 })
        let features = Set(children.compactMap { child in
            child.name == "feature" ? child.getAttribute("var") : nil
        })
        let muc = children.contains { child in
            child.name == "identity" && child.getAttribute("category") == "conference" && child.getAttribute("type") == "text"
        }
        var uploadForm: Element?
        for form in children where form.name == "x" && form.xmlns == "jabber:x:data" {
            let fields = form.mapChildren(transform: { $0 })
            for field in fields {
                let isUploadForm = field.name == "field"
                    && field.getAttribute("var") == "FORM_TYPE"
                    && field.findChild(name: "value")?.value == "urn:xmpp:http:upload:0"
                if isUploadForm {
                    uploadForm = form
                    break
                }
            }
            if uploadForm != nil { break }
        }
        let limit = uploadForm?.mapChildren(transform: { field -> Int64? in
            guard field.name == "field", field.getAttribute("var") == "max-file-size", let text = field.findChild(name: "value")?.value,
                  let bytes = Int64(text), bytes > 0 else { return nil }
            return bytes
        }).compactMap { $0 }.first
        return .init(jid: jid, features: features, groupChat: muc, maximumUploadBytes: limit)
    }
}

/// Prevent SASL credentials being sent on a server that omits STARTTLS.
final class AnalysisAuthModule: AuthModule {
    private let authenticate: Bool
    private let transportReady: (Bool) -> Void

    init(authenticate: Bool, transportReady: @escaping (Bool) -> Void) {
        self.authenticate = authenticate
        self.transportReady = transportReady
        super.init()
    }

    override func login() {
        let secure = (context as? XMPPClient)?.connector?.activeFeatures.contains(.TLS) == true
        transportReady(secure)
        if secure && authenticate { super.login() }
    }
}
