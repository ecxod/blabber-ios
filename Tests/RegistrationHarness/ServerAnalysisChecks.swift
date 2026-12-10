import Foundation
import Martin
import Security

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
        print("Server analysis native checks passed: domain-bound TLS, no plaintext SASL, isolated client and discovery parsing.")
    }
}
