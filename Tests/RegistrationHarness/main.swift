import Foundation
import Security
import Martin

SecureRegistrationFlowChecks.run();
try CallHistorySyncChecks.run();
GroupCreationChecks.run();
MucPrivateMessageChecks.run();
try MessageReactionChecks.run();
MucManagementChecks.run();
OMEMOTrustChecks.run();
AccountPresenceChecks.run();
RosterNotesChecks.run();

struct NoNetworkTLSProvider: NetworkProcessorProvider {
    let providedFeatures: [ConnectorFeature] = [.TLS];
    func supply() -> SocketConnector.NetworkProcessor { fatalError("Regression must not open a socket") }
}
class CaptureLegacyClient: XMPPClient {
    var captured: ConnectorOptions?;
    override func login(lastSeeOtherHost: ConnectorEndpoint? = nil) { captured = connectionConfiguration.connectorOptions }
}
class CaptureRegistrationClient: RegistrationXMPPClient {
    var captured: SocketConnectorNetwork.Options?;
    var starts = 0;
    override func startConfiguredConnection() {
        captured = connectionConfiguration.connectorOptions as? SocketConnectorNetwork.Options;
        starts += 1;
    }
}
func task(_ client: XMPPClient, validator: ((SecTrust) -> Bool)?) -> InBandRegistrationModule.AccountRegistrationTask {
    return InBandRegistrationModule.AccountRegistrationTask(client: client, domainName: DeploymentPolicy.accountDomain,
        onForm: { _, _, _ in fatalError("No socket should be open") }, sslCertificateValidator: validator,
        onCertificateValidationError: { _, _ in fatalError("No socket should be open") }, completionHandler: { _ in });
}

// Reproduce build 19 with the actual library: task initialization discards the
// preconfigured network options and switches to the legacy default validator.
let legacy = CaptureLegacyClient(eventBus: nil);
legacy.connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self) { options in
    options.connectionDetails = .init(proto: .XMPPS, host: DeploymentPolicy.xmppHost, port: DeploymentPolicy.xmppPort);
    options.networkProcessorProviders.append(NoNetworkTLSProvider());
};
let legacyTask = task(legacy, validator: nil);
precondition(legacy.captured is SocketConnector.Options, "Reproduce registration's connector reset");
if let options = legacy.captured as? SocketConnector.Options {
    precondition(options.connectionDetails == nil && options.networkProcessorProviders.isEmpty);
    guard case .default = options.sslCertificateValidation else { fatalError("Expected the old default TLS path") };
};

let client = CaptureRegistrationClient(tlsProvider: NoNetworkTLSProvider());
let registration = task(client, validator: RegistrationXMPPClient.validateServerCertificate);
func configured() -> SocketConnectorNetwork.Options {
    guard let options = client.captured, let endpoint = options.connectionDetails else { fatalError("Lost network connector or endpoint") };
    precondition(endpoint.proto == .XMPPS && endpoint.host == "xmpp.de" && endpoint.port == 5223);
    precondition(!client.connectionConfiguration.useSeeOtherHost);
    precondition(options.networkProcessorProviders.filter { $0.providedFeatures.contains(.TLS) }.count == 1);
    return options;
}
let options = configured();
guard case .customValidator(let validate) = options.sslCertificateValidation else { fatalError("Registration did not keep its explicit server validator") };
let folder = URL(fileURLWithPath: "Tests/fixtures/xmpp-tls-20261205");
func certificate(_ name: String) throws -> SecCertificate {
    return SecCertificateCreateWithData(nil, try Data(contentsOf: folder.appendingPathComponent(name)) as CFData)!;
}
let chain = try (0..<4).map { try certificate("chain-\($0).der") };
let root = try certificate("isrg-root-x1.der");
let wrongRoot = try certificate("unrelated-test-root.der");
func trust(_ certificates: [SecCertificate], date: String = "2026-12-05T00:00:00Z", anchor: SecCertificate? = nil) -> SecTrust {
    var result: SecTrust?;
    precondition(SecTrustCreateWithCertificates(certificates as CFArray, SecPolicyCreateBasicX509(), &result) == errSecSuccess);
    let value = result!;
    precondition(SecTrustSetAnchorCertificates(value, [anchor ?? root] as CFArray) == errSecSuccess);
    precondition(SecTrustSetAnchorCertificatesOnly(value, true) == errSecSuccess);
    precondition(SecTrustSetNetworkFetchAllowed(value, false) == errSecSuccess);
    precondition(SecTrustSetVerifyDate(value, ISO8601DateFormatter().date(from: date)! as CFDate) == errSecSuccess);
    return value;
}
precondition(validate(trust(chain)), "Real registration validator must accept the valid xmpp.de certificate");
ServerAnalysisChecks.run(trust: trust(chain));
precondition(!validate(trust([wrongRoot])), "Wrong host/untrusted certificate must fail");
precondition(!validate(trust(chain, anchor: wrongRoot)), "Untrusted chain must fail");
precondition(!validate(trust(chain, date: "2027-02-01T00:00:00Z")), "Expired certificate must fail");
client.login();
_ = configured();
precondition(client.starts == 2, "Retry must preserve the same connector and TLS settings");
precondition(registration.getAcceptedCertificate() == nil, "Valid certificate must not require a trust exception");
print("Real registration task passed: legacy reset reproduced; endpoint, provider and explicit server trust survive initialization and retry");

// A foreign registration must preserve manual STARTTLS or automatic SRV on every retry.
let external = CaptureRegistrationClient(tlsProvider: NoNetworkTLSProvider())
external.registrationDomain = "jabber.de"
external.endpoint = .init(proto: .XMPP, host: "gateway.example.org", port: 15222)
external.resource = "chosen-device"
let externalTask = SecureAccountRegistrationTask(client: external, domainName: "jabber.de", onForm: { _, _, _ in fatalError("No sockets") }, sslCertificateValidator: { TLSServerTrust.evaluate($0, hostname: "jabber.de") }, completionHandler: { _ in })
precondition(external.captured?.connectionDetails?.host == "gateway.example.org" && external.captured?.connectionDetails?.port == 15222 && external.captured?.connectionDetails?.proto == .XMPP)
precondition(external.connectionConfiguration.resource == "chosen-device" && !external.connectionConfiguration.disableTLS)
guard case .customValidator(let externalTrust) = external.captured!.sslCertificateValidation else { fatalError("Foreign trust was lost") }
precondition(!externalTrust(trust(chain)), "xmpp.de certificate must not validate jabber.de")
external.login()
precondition(external.starts == 2 && external.captured?.connectionDetails?.port == 15222)
external.endpoint = nil
external.login()
precondition(external.captured?.connectionDetails == nil, "Automatic foreign registration must resolve the requested domain")
var blocked = false
externalTask.onUnsafeSubmission = { blocked = true }
externalTask.submit(form: JabberDataElement(type: .submit))
precondition(blocked, "Registration without active TLS must not send a password")
withExtendedLifetime(externalTask) {}

// The app's flow must not query a registration form (or send preauth/password)
// before TLS. Captured login opens no socket and has no connector features.
let flowClient = CaptureRegistrationClient(tlsProvider: NoNetworkTLSProvider())
flowClient.registrationDomain = "jabber.de"
var flowRejectedPlaintext = false
let flow = SecureAccountRegistrationFlow(client: flowClient, domainName: "jabber.de", preauth: "synthetic-token", onForm: { _, _, _ in fatalError("No TLS, hence no registration form") }, completionHandler: { result in
    if case .failure = result { flowRejectedPlaintext = true }
})
precondition(flowClient.starts == 1 && flowClient.captured?.connectionDetails == nil)
flow.connectionReady()
precondition(flowRejectedPlaintext, "Registration must reject an unprotected session before requesting its form")
flow.submit(form: JabberDataElement(type: .submit))
withExtendedLifetime(flow) {}

// Probe the real public server through the library's legacy registration flow
// as well: its explicit validator must retrieve the form without a trust override.
// This sends no username/password and never submits or creates an account.
if CommandLine.arguments.contains("--live") {
    var outcome: Bool?;
    var probe: InBandRegistrationModule.AccountRegistrationTask?;
    let liveClient = XMPPClient();
    liveClient.connectionConfiguration.useSeeOtherHost = false;
    probe = InBandRegistrationModule.AccountRegistrationTask(client: liveClient, domainName: DeploymentPolicy.accountDomain,
        onForm: { _, _, _ in DispatchQueue.main.async { if outcome == nil { outcome = true } } },
        sslCertificateValidator: RegistrationXMPPClient.validateServerCertificate,
        onCertificateValidationError: { _, _ in DispatchQueue.main.async { if outcome == nil { outcome = false } } },
        completionHandler: { result in
            if case .failure = result { DispatchQueue.main.async { if outcome == nil { outcome = false } } };
        });
    let deadline = Date().addingTimeInterval(30);
    while outcome == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) };
    probe?.cancel();
    precondition(outcome == true, "Live registration form retrieval failed or required a certificate exception");
    print("Live xmpp.de registration form retrieved with system server trust, no certificate exception and no account submission");
}
withExtendedLifetime((legacyTask, registration)) {}
