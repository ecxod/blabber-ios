import Foundation
import Security
import Combine
import Martin
#if canImport(Shared)
import Shared
#endif

/// Martin's registration task rewrites connectorOptions to the legacy stream
/// connector immediately before login (and again after certificate acceptance).
/// Reapply this deployment's network connector at the last point before login.
class RegistrationXMPPClient: XMPPClient {
    private let tlsProvider: NetworkProcessorProvider;
    var registrationDomain = DeploymentPolicy.accountDomain
    var endpoint: SocketConnectorNetwork.Endpoint?
    var resource: String?

    init(tlsProvider: NetworkProcessorProvider) {
        self.tlsProvider = tlsProvider;
        super.init(eventBus: nil);
    }

    static func validateServerCertificate(_ trust: SecTrust) -> Bool {
        return TLSServerTrust.evaluate(trust, hostname: DeploymentPolicy.accountDomain);
    }

    override func login(lastSeeOtherHost: ConnectorEndpoint? = nil) {
        // Preserve the task's explicit validator or an explicitly accepted pin.
        let legacyValidation = (connectionConfiguration.connectorOptions as? SocketConnector.Options)?.sslCertificateValidation;
        connectionConfiguration.useSeeOtherHost = false;
        let certificateDomain = registrationDomain
        connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self) { options in
            options.connectionDetails = endpoint ?? (registrationDomain.lowercased() == DeploymentPolicy.accountDomain ? .init(proto: .XMPPS, host: DeploymentPolicy.xmppHost, port: DeploymentPolicy.xmppPort) : nil)
            options.dnsResolver = XMPPDNSSrvResolver(directTlsEnabled: true)
            options.sslCertificateValidation = legacyValidation ?? .customValidator { trust in TLSServerTrust.evaluate(trust, hostname: certificateDomain) }
            options.networkProcessorProviders.removeAll { $0.providedFeatures.contains(.TLS) };
            options.networkProcessorProviders.append(tlsProvider);
        };
        connectionConfiguration.disableTLS = false
        connectionConfiguration.resource = resource
        startConfiguredConnection();
    }

    /// Separate transport start from configuration so the real registration task
    /// can be tested without opening a socket or creating an account.
    func startConfiguredConnection() {
        super.login(lastSeeOtherHost: nil);
    }
}

/// The upstream task can resubmit after reconnecting; enforce TLS at every submission.
final class SecureAccountRegistrationTask: InBandRegistrationModule.AccountRegistrationTask {
    var onUnsafeSubmission: (() -> Void)?
    override func submit(form: JabberDataElement) {
        guard client?.connector?.activeFeatures.contains(.TLS) == true else {
            cancel()
            onUnsafeSubmission?()
            return
        }
        super.submit(form: form)
    }
}


/// Starts IBR only after session logic has completed TLS, including STARTTLS.
/// The SDK task observes raw stream features before session logic upgrades TLS.
final class SecureAccountRegistrationFlow {
    private let client: XMPPClient
    private let domain: String
    private let preauth: String?
    private let onForm: (JabberDataElement, [BobData], SecureAccountRegistrationFlow) -> Void
    private let completion: (Result<Void, XMPPError>) -> Void
    private var subscriptions = Set<AnyCancellable>()
    private var deadline: DispatchWorkItem?
    private var stopped = false
    private var requestedForm = false
    private var usesDataForm = false
    private var submitting = false

    init(client: XMPPClient, domainName: String, preauth: String? = nil,
         onForm: @escaping (JabberDataElement, [BobData], SecureAccountRegistrationFlow) -> Void,
         completionHandler: @escaping (Result<Void, XMPPError>) -> Void) {
        self.client = client; self.domain = domainName; self.preauth = preauth
        self.onForm = onForm; self.completion = completionHandler
        client.connectionConfiguration.userJid = BareJID(domainName)
        client.connectionConfiguration.disableTLS = false
        client.connectionConfiguration.disableCompression = true
        client.modulesManager.register(StreamFeaturesModule())
        client.modulesManager.register(InBandRegistrationModule())
        client.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self = self, !self.stopped else { return }
            switch state {
            case .connected: self.connectionReady()
            case .disconnected(let reason):
                let error: XMPPError
                if case .sslCertError = reason { error = .not_authorized(NSLocalizedString("Server certificate validation failed. No certificate exception was accepted.", comment: "server check transport")) }
                else { error = .service_unavailable() }
                self.fail(error)
            default: break
            }
        }.store(in: &subscriptions)
        let timeout = DispatchWorkItem { [weak self] in self?.fail(.service_unavailable()) }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: timeout)
        client.login()
    }
    private var secure: Bool { client.isConnected && client.connector?.activeFeatures.contains(.TLS) == true }
    func connectionReady() {
        guard !stopped, !requestedForm else { return }
        guard secure else { fail(.not_allowed(NSLocalizedString("The server did not establish TLS. No password was sent.", comment: "server check transport"))); return }
        requestedForm = true
        if let preauth = preauth {
            guard client.module(.streamFeatures).streamFeatures.contains(.ibrPreAuth) else { fail(.not_allowed()); return }
            let iq = Iq(); iq.type = .set; iq.to = JID(domain)
            iq.addChild(Element(name: "preauth", attributes: ["token": preauth, "xmlns": "urn:xmpp:pars:0"]))
            client.writer.write(iq, timeout: 15) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self, !self.stopped else { return }
                    switch result {
                    case .success: self.retrieveForm()
                    case .failure(let error): self.fail(error)
                    }
                }
            }
        } else { retrieveForm() }
    }
    private func retrieveForm() {
        guard !stopped, secure else { fail(.service_unavailable()); return }
        let iq = Iq(); iq.type = .get; iq.to = JID(domain)
        iq.addChild(Element(name: "query", xmlns: "jabber:iq:register"))
        client.writer.write(iq, timeout: 15) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, !self.stopped else { return }
                do {
                    guard self.secure else { throw XMPPError.service_unavailable() }
                    let stanza = try result.get()
                    guard stanza.element.stringValue.utf8.count <= 2 * 1024 * 1024, let query = stanza.findChild(name: "query", xmlns: "jabber:iq:register") else { throw XMPPError.not_acceptable() }
                    let form: JabberDataElement
                    if let x = query.findChild(name: "x", xmlns: "jabber:x:data") {
                        guard let parsed = JabberDataElement(from: x), parsed.fieldNames.count <= 64 else { throw XMPPError.not_acceptable() }
                        form = parsed; self.usesDataForm = true
                    } else {
                        form = JabberDataElement(type: .form)
                        if let instructions = query.findChild(name: "instructions")?.value { form.instructions = [instructions] }
                        if query.findChild(name: "username") != nil { form.addField(TextSingleField(name: "username", required: true)) }
                        if query.findChild(name: "password") != nil { form.addField(TextPrivateField(name: "password", required: true)) }
                        if query.findChild(name: "email") != nil { form.addField(TextSingleField(name: "email", required: true)) }
                        guard form.fieldNames.contains("username"), form.fieldNames.contains("password") else { throw XMPPError.feature_not_implemented }
                    }
                    self.deadline?.cancel(); self.deadline = nil
                    self.onForm(form, query.children.compactMap { BobData(from: $0) }, self)
                } catch { self.fail((error as? XMPPError) ?? .not_acceptable()) }
            }
        }
    }
    func submit(form: JabberDataElement) {
        guard !stopped, !submitting else { return }
        guard secure else { fail(.not_allowed(NSLocalizedString("The server did not establish TLS. No password was sent.", comment: "server check transport"))); return }
        submitting = true
        let reply: (Result<Void, XMPPError>) -> Void = { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, !self.stopped else { return }
                self.submitting = false
                if case .success = result { self.cancel() }
                self.completion(result)
            }
        }
        if usesDataForm { client.module(.inBandRegistration).submitRegistrationForm(form: form, completionHandler: reply) }
        else {
            client.module(.inBandRegistration).register(username: (form.getField(named: "username") as? TextSingleField)?.value,
                password: (form.getField(named: "password") as? TextPrivateField)?.value,
                email: (form.getField(named: "email") as? TextSingleField)?.value, completionHandler: reply)
        }
    }
    private func fail(_ error: XMPPError) {
        guard !stopped else { return }
        cancel(); completion(.failure(error))
    }
    func getAcceptedCertificate() -> SslCertificateInfo? { nil }
    func cancel() {
        guard !stopped else { return }
        stopped = true
        deadline?.cancel(); deadline = nil
        subscriptions.removeAll()
        _ = client.disconnect(true)
    }
    deinit { cancel() }
}
