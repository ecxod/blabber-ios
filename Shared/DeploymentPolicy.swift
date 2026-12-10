import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Network destinations owned by this deployment. Protocol namespaces are not destinations.
public enum DeploymentPolicy {
    public static let accountDomain = "xmpp.de"
    public static let xmppHost = "xmpp.de"
    public static let xmppPort = 5223
    public static let pushService = "push-blabber.xmpp.de"

    public static func allowsAccount(localPart: String?, domain: String) -> Bool {
        return !(localPart?.isEmpty ?? true) && domain.lowercased() == accountDomain
    }

    public static func allowsServiceHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return host == accountDomain || host.hasSuffix("." + accountDomain)
    }

    public static func allowsPushService(_ jid: String) -> Bool {
        return jid.lowercased() == pushService
    }

    public static func allowsHTTP(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host,
              url.user == nil, url.password == nil else {
            return false
        }
        return allowsServiceHost(host)
    }

    public enum Violation: LocalizedError {
        case account, service

        public var errorDescription: String? {
            switch self {
            case .account:
                return "This app only supports accounts on xmpp.de."
            case .service:
                return "This app only connects to services operated on xmpp.de."
            }
        }
    }
}

/// Use only after checking the initial URL with allowsHTTP. Redirects need their own check.
open class DeploymentSessionDelegate: NSObject, URLSessionTaskDelegate {
    public override init() { super.init() }
    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, DeploymentPolicy.allowsHTTP(url) else {
            task.cancel()
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

public enum DeploymentHTTP {
    public static let session = URLSession(configuration: .ephemeral,
                                          delegate: DeploymentSessionDelegate(), delegateQueue: nil)
}
