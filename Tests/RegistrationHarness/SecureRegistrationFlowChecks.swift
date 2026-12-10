import Foundation
import Combine
import Martin

/// Runs the app's actual flow through Martin session logic with scripted TLS phases.
enum SecureRegistrationFlowChecks {
    static func run() {
        for mode in ["plain", "data", "noTLS"] {
            let client = XMPPClient(eventBus: nil)
            client.connectionConfiguration.modifyConnectorOptions(type: RegistrationFixtureOptions.self) { $0.mode = mode }
            var outcome: Result<Void, XMPPError>?
            var forms = 0
            let flow = SecureAccountRegistrationFlow(client: client, domainName: "registration.example.org", onForm: { form, _, flow in
                forms += 1
                (form.getField(named: "username") as? TextSingleField)?.value = "synthetic-user"
                (form.getField(named: "password") as? TextPrivateField)?.value = "synthetic-not-a-real-password"
                flow.submit(form: form)
            }, completionHandler: { outcome = $0 })
            let deadline = Date().addingTimeInterval(10)
            while outcome == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            guard let connector = RegistrationFixtureConnector.latest else { fatalError("No scripted connector") }
            precondition(connector.insecureRequests == 0, "Registration queried or submitted before TLS")
            if mode == "noTLS" {
                guard case .failure? = outcome else { fatalError("Unprotected registration must fail") }
                precondition(forms == 0 && connector.submissions == 0)
            } else {
                guard case .success? = outcome else { fatalError("TLS registration failed for \(mode): \(String(describing: outcome))") }
                precondition(forms == 1 && connector.submissions == 1 && connector.tlsActivations == 1, "STARTTLS must complete before one form and one submission")
            }
            flow.cancel()
        }
        let stripped = XMPPClient(eventBus: nil)
        stripped.connectionConfiguration.userJid = BareJID("synthetic@registration.example.org")
        stripped.connectionConfiguration.credentials = .password(password: "synthetic-password", authenticationName: nil, cache: nil)
        stripped.connectionConfiguration.modifyConnectorOptions(type: RegistrationFixtureOptions.self) { $0.mode = "noTLS" }
        stripped.modulesManager.register(StreamFeaturesModule())
        stripped.modulesManager.register(SaslModule())
        let auth = stripped.modulesManager.register(TLSRequiredAuthModule())
        var authDenied = false
        let authObservation = auth.$state.receive(on: DispatchQueue.main).sink { state in
            if case .error(let error) = state, (error as? XMPPError)?.errorCondition == .not_authorized { authDenied = true }
        }
        stripped.login()
        let authDeadline = Date().addingTimeInterval(5)
        while !authDenied && Date() < authDeadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(authDenied, "A stripped STARTTLS feature must block normal sign-in")
        withExtendedLifetime(authObservation) {}
        precondition(RegistrationFixtureConnector.latest?.insecureRequests == 0)
        _ = stripped.disconnect(true)
        RegistrationFixtureConnector.latest = nil
        print("Secure registration flow PASS: real Martin STARTTLS phases, plain/data forms, one submission, no form or password without TLS.")
    }
}
private struct RegistrationFixtureOptions: ConnectorOptions {
    var connector: Connector.Type { RegistrationFixtureConnector.self }
    var mode = "plain"
    init() {}
}
private final class RegistrationFixtureConnector: ConnectorBase, Connector {
    static let supportedProtocols: [ConnectorProtocol] = [.XMPP, .XMPPS]
    static var latest: RegistrationFixtureConnector?
    var currentEndpoint: ConnectorEndpoint? { nil }
    private let mode: String
    private(set) var insecureRequests = 0
    private(set) var submissions = 0
    private(set) var tlsActivations = 0
    required init(context: Context) {
        mode = (context.connectionConfiguration.connectorOptions as! RegistrationFixtureOptions).mode
        super.init(context: context)
        availableFeatures = mode == "noTLS" ? [] : [.TLS]
        Self.latest = self
    }
    func start(endpoint: ConnectorEndpoint?) {
        state = .connecting
        state = .connected
        streamEvents.send(.streamStart)
    }
    func activate(feature: ConnectorFeature) {
        precondition(feature == .TLS)
        tlsActivations += 1
        activeFeatures.insert(.TLS)
        restartStream()
    }
    func restartStream() { streamEvents.send(.streamStart) }
    func stop(force: Bool, completionHandler: @escaping () -> Void) {
        state = .disconnected(.none)
        completionHandler()
    }
    func prepareEndpoint(withResumptionLocation location: String?) -> ConnectorEndpoint? { nil }
    func prepareEndpoint(withSeeOtherHost seeOtherHost: String?) -> ConnectorEndpoint? { nil }
    func send(_ data: StreamEvent, completion: WriteCompletion) {
        switch data {
        case .streamOpen:
            let features = Element(name: "features", xmlns: "http://etherx.jabber.org/streams")
            if !activeFeatures.contains(.TLS) && mode != "noTLS" { features.addChild(Element(name: "starttls", xmlns: "urn:ietf:params:xml:ns:xmpp-tls")) }
            features.addChild(Element(name: "register", xmlns: "http://jabber.org/features/iq-register"))
            streamEvents.send(.stanza(Stanza.from(element: features)))
        case .stanza(let stanza):
            guard let iq = stanza as? Iq else { fatalError("Unexpected registration traffic") }
            if !activeFeatures.contains(.TLS) { insecureRequests += 1 }
            let reply = Iq(); reply.type = .result; reply.id = iq.id; reply.from = JID("registration.example.org")
            if iq.type == .get {
                if mode == "data" {
                    reply.addChild(Element.from(string: "<query xmlns='jabber:iq:register'><x xmlns='jabber:x:data' type='form'><field var='username' type='text-single'><required/></field><field var='password' type='text-private'><required/></field></x></query>")!)
                } else { reply.addChild(Element.from(string: "<query xmlns='jabber:iq:register'><username/><password/></query>")!) }
            } else {
                precondition(iq.type == .set)
                submissions += 1
                precondition(iq.element.stringValue.contains("synthetic-not-a-real-password"))
            }
            streamEvents.send(.stanza(reply))
        default: break
        }
    }
}
