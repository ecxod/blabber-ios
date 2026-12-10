import Foundation
import Martin

/// Every login, including reconnects and the share extension, requires active TLS.
public final class TLSRequiredAuthModule: AuthModule {
    public override init() { super.init() }
    public override func login() {
        guard (context as? XMPPClient)?.connector?.activeFeatures.contains(.TLS) == true else {
            update(state: .error(XMPPError.not_authorized(NSLocalizedString("The server did not establish TLS. No password was sent.", comment: "server check transport"))))
            return
        }
        super.login()
    }
}
