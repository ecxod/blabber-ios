import Foundation
import Security

/// Validate a remote TLS server using Apple's system trust and hostname rules.
/// `true` selects serverAuth; `false` would incorrectly require clientAuth.
public enum TLSServerTrust {
    public static func evaluate(_ trust: SecTrust, hostname: String?) -> Bool {
        guard let hostname = hostname, !hostname.isEmpty else { return false };
        let policy = SecPolicyCreateSSL(true, hostname as CFString);
        guard SecTrustSetPolicies(trust, policy) == errSecSuccess else { return false };
        return SecTrustEvaluateWithError(trust, nil);
    }
}
