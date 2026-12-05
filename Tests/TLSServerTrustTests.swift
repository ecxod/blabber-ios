import Foundation
import Security

@main
struct TLSServerTrustTests {
    static func main() throws {
        let folder = URL(fileURLWithPath: "Tests/fixtures/xmpp-tls-20261205");
        func certificate(_ name: String) throws -> SecCertificate {
            let data = try Data(contentsOf: folder.appendingPathComponent(name));
            return SecCertificateCreateWithData(nil, data as CFData)!;
        }
        let chain = try (0..<4).map { try certificate("chain-\($0).der") };
        let root = try certificate("isrg-root-x1.der");
        let date = ISO8601DateFormatter().date(from: "2026-12-05T00:00:00Z")!;
        func trust(_ certificates: [SecCertificate], at date: Date, anchor: SecCertificate? = nil) -> SecTrust {
            var result: SecTrust?;
            precondition(SecTrustCreateWithCertificates(certificates as CFArray, SecPolicyCreateBasicX509(), &result) == errSecSuccess);
            let trust = result!;
            precondition(SecTrustSetAnchorCertificates(trust, [anchor ?? root] as CFArray) == errSecSuccess);
            precondition(SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess);
            precondition(SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess);
            precondition(SecTrustSetVerifyDate(trust, date as CFDate) == errSecSuccess);
            return trust;
        }
        precondition(TLSServerTrust.evaluate(trust(chain, at: date), hostname: "xmpp.de"), "Actual xmpp.de server chain must pass");
        precondition(!TLSServerTrust.evaluate(trust(chain, at: date), hostname: "wrong.example"), "Wrong hostname must fail");
        precondition(!TLSServerTrust.evaluate(trust(chain, at: date), hostname: nil), "Missing hostname must fail");
        precondition(!TLSServerTrust.evaluate(trust(chain, at: date), hostname: ""), "Empty hostname must fail");
        let unrelatedRoot = try certificate("unrelated-test-root.der");
        precondition(!TLSServerTrust.evaluate(trust(chain, at: date, anchor: unrelatedRoot), hostname: "xmpp.de"), "Untrusted chain must fail");
        let expired = ISO8601DateFormatter().date(from: "2027-02-01T00:00:00Z")!;
        precondition(!TLSServerTrust.evaluate(trust(chain, at: expired), hostname: "xmpp.de"), "Expired leaf must fail");
        let oldPolicy = trust(chain, at: date);
        precondition(SecTrustSetPolicies(oldPolicy, SecPolicyCreateSSL(false, "xmpp.de" as CFString)) == errSecSuccess);
        precondition(!SecTrustEvaluateWithError(oldPolicy, nil), "Reproduce the legacy clientAuth rejection");
        print("TLS server trust passed: real chain accepted, clientAuth regression reproduced, wrong/missing host, untrusted and expired chain rejected");
    }
}
