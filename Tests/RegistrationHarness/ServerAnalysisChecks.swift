import Foundation
import Martin
import Security
import Combine

enum ServerAnalysisChecks {
    static func run(trust: SecTrust) {
        let target = ServerAnalysisReport.Target("existing@xmpp.de")!
        var transportCalls = [Bool]()
        let client = ServerAnalysisProbe.makeClient(target: target, password: "synthetic-not-a-real-password", tlsProvider: NoNetworkTLSProvider(), transportReady: { transportCalls.append($0) })
        let options = client.connectionConfiguration.connectorOptions as! SocketConnectorNetwork.Options
        precondition(options.connectionDetails == nil, "Use DNS for the requested domain, not the deployment endpoint")
        precondition(client.connectionConfiguration.userJid.stringValue == "existing@xmpp.de")
        precondition(client.connectionConfiguration.resource!.hasPrefix("Blabber-analysis-"))
        precondition(client.moduleOrNil(.presence) == nil && client.moduleOrNil(.message) == nil && client.moduleOrNil(.roster) == nil)
        precondition(client.moduleOrNil(.inBandRegistration) == nil, "The check must not create accounts")
        precondition(client.moduleOrNil(PushNotificationsModule.self) == nil, "The check must not register device tokens")
        client.module(.auth).login() // No connector, hence no TLS: must NOT enter SASL.
        precondition(transportCalls == [false])
        precondition(client.module(.auth).state == .notAuthorized)
        guard case .customValidator(let validate) = options.sslCertificateValidation else { fatalError("Explicit server trust required") }
        precondition(validate(trust), "Valid xmpp.de trust fixture")
        let foreign = ServerAnalysisProbe.makeClient(target: .init("jabber.de")!, password: "", tlsProvider: NoNetworkTLSProvider(), transportReady: { _ in })
        guard case .customValidator(let validateForeign) = (foreign.connectionConfiguration.connectorOptions as! SocketConnectorNetwork.Options).sslCertificateValidation else { fatalError("Explicit foreign server trust required") }
        precondition(!validateForeign(trust), "An xmpp.de certificate must never validate for jabber.de")
        let override = SocketConnectorNetwork.Endpoint(proto: .XMPP, host: "gateway.example.org", port: 15222)
        let manual = ServerAnalysisProbe.makeClient(target: .init("user@jabber.de")!, password: "synthetic", tlsProvider: NoNetworkTLSProvider(), endpoint: override, resource: "chosen-device", transportReady: { _ in })
        let manualOptions = manual.connectionConfiguration.connectorOptions as! SocketConnectorNetwork.Options
        precondition(manualOptions.connectionDetails?.host == override.host && manualOptions.connectionDetails?.port == 15222 && manualOptions.connectionDetails?.proto == .XMPP)
        precondition(manual.connectionConfiguration.userJid.stringValue == "user@jabber.de" && manual.connectionConfiguration.resource!.hasPrefix("chosen-device-check-"))
        guard case .customValidator(let manualTrust) = manualOptions.sslCertificateValidation else { fatalError("Manual endpoint must not disable TLS validation") }
        precondition(!manualTrust(trust), "Changing the network endpoint must not change the account's certificate identity")
        let iq = Iq()
        iq.addChild(Element.from(string: "<query xmlns='http://jabber.org/protocol/disco#info'><feature var='urn:xmpp:http:upload:0'/><x xmlns='jabber:x:data'><field var='FORM_TYPE'><value>unrelated</value></field><field var='max-file-size'><value>999999</value></field></x><x xmlns='jabber:x:data'><field var='FORM_TYPE'><value>urn:xmpp:http:upload:0</value></field><field var='max-file-size'><value>123456</value></field></x></query>")!)
        let info = ServerAnalysisProbe.info(iq, jid: "upload.example.org")!
        precondition(info.features.contains("urn:xmpp:http:upload:0") && info.maximumUploadBytes == 123456)
        precondition(ServerAnalysisProbe.info(Iq(), jid: "example.org") == nil, "An empty reply is not a successful empty discovery result")
        let probe = ServerAnalysisProbe()
        let account = BareJID("existing@xmpp.de")
        probe.start(account: account, client: nil)
        precondition(!probe.isRunning && probe.report?.completed == true)
        precondition(probe.report?.authenticated == nil)
        precondition(probe.report?.serverFeatures == nil && probe.report?.accountFeatures == nil)
        precondition(probe.report!.summary.contains(probe.report!.authenticationProblem!))
        probe.cancel()
        probe.start(account: account, client: foreign)
        precondition(probe.report?.authenticated == nil, "Never query a different account's connection")
        probe.start(account: account, client: client)
        precondition(!probe.isRunning, "A disconnected client must not start discovery or log in")
        guard case .password(let password, _, _) = client.connectionConfiguration.credentials else {
            fatalError("A borrowed account's credentials must be preserved")
        }
        precondition(password == "synthetic-not-a-real-password")
        probe.reset()
        precondition(probe.report == nil)

        let live = BorrowedAnalysisClient(eventBus: nil)
        live.connectionConfiguration.userJid = account
        live.connectionConfiguration.credentials = .password(password: "borrowed-secret", authenticationName: nil, cache: nil)
        live.modulesManager.register(StreamFeaturesModule())
        probe.start(account: account, client: live)
        precondition(probe.isRunning && probe.report?.authenticated == true)
        probe.cancel()
        precondition(!probe.isRunning && probe.report?.cancelled == true)
        probe.start(account: account, client: live)
        precondition(probe.isRunning)
        probe.reset()
        precondition(probe.report == nil && !probe.isRunning)
        precondition(live.logins == 0 && live.disconnects == 0, "Starting, cancelling and resetting discovery must leave the live connection alone")
        guard case .password(let retained, _, _) = live.connectionConfiguration.credentials else {
            fatalError("Cancelling discovery must never clear the active account's credentials")
        }
        precondition(retained == "borrowed-secret")
        print("Server analysis native checks passed: domain-bound TLS, no plaintext SASL, isolated client and discovery parsing.")
    }
}

/// Simulates an already connected account without creating a connector or socket.
private final class BorrowedAnalysisClient: XMPPClient {
    var logins = 0
    var disconnects = 0
    override var isConnected: Bool { true }
    override func login(lastSeeOtherHost: ConnectorEndpoint? = nil) { logins += 1 }
    override func disconnect(_ force: Bool = false) -> AnyPublisher<Void, XMPPError> {
        disconnects += 1
        return Just(()).setFailureType(to: XMPPError.self).eraseToAnyPublisher()
    }
}
