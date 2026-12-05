import Foundation
import Security
import Martin
#if canImport(Shared)
import Shared
#endif

/// Martin's registration task rewrites connectorOptions to the legacy stream
/// connector immediately before login (and again after certificate acceptance).
/// Reapply this deployment's network connector at the last point before login.
class RegistrationXMPPClient: XMPPClient {
    private let tlsProvider: NetworkProcessorProvider;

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
        connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self) { options in
            options.connectionDetails = .init(proto: .XMPPS, host: DeploymentPolicy.xmppHost, port: DeploymentPolicy.xmppPort);
            options.sslCertificateValidation = legacyValidation ?? .customValidator(Self.validateServerCertificate);
            options.networkProcessorProviders.removeAll { $0.providedFeatures.contains(.TLS) };
            options.networkProcessorProviders.append(tlsProvider);
        };
        startConfiguredConnection();
    }

    /// Separate transport start from configuration so the real registration task
    /// can be tested without opening a socket or creating an account.
    func startConfiguredConnection() {
        super.login(lastSeeOtherHost: nil);
    }
}
