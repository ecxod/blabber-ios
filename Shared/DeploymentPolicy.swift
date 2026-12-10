import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Valid XMPP destinations; the app-operated push gateway remains a separate service boundary.
public enum DeploymentPolicy {
    public static let accountDomain = "xmpp.de"
    public static let xmppHost = "xmpp.de"
    public static let xmppPort = 5223
    public static let pushService = "push-blabber.xmpp.de"

    public static func allowsAccount(localPart: String?, domain: String) -> Bool {
        guard let localPart = localPart, !localPart.isEmpty, localPart.utf8.count <= 1023,
              !localPart.contains(where: { $0.isWhitespace || $0.isNewline }),
              !localPart.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              localPart.rangeOfCharacter(from: CharacterSet(charactersIn: "\"&'/:<>@")) == nil else { return false }
        return allowsServiceHost(domain)
    }

    public static func allowsServiceHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253, !host.hasSuffix("."),
              !host.contains(where: { $0.isWhitespace || $0.isNewline }),
              host.rangeOfCharacter(from: CharacterSet(charactersIn: "/@:#?%\\")) == nil,
              let components = URLComponents(string: "https://" + host), let normalized = components.host,
              components.user == nil, components.password == nil, components.port == nil,
              components.path.isEmpty, components.query == nil, components.fragment == nil else { return false }
        return normalized.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0.utf8.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
            $0.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" }
        }
    }

    // The deployed APNs gateway currently accepts only this domain.
    public static func allowsPushAccount(domain: String) -> Bool { domain.lowercased() == accountDomain }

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
                return "Enter a valid XMPP account and server domain."
            case .service:
                return "Enter a valid server address using a secure connection."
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

/// APNs device data must stay on the app-operated gateway even after redirects.
public final class GatewaySessionDelegate: DeploymentSessionDelegate {
    public override func urlSession(_ session: URLSession, task: URLSessionTask,
                                    willPerformHTTPRedirection response: HTTPURLResponse,
                                    newRequest request: URLRequest,
                                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, DeploymentPolicy.allowsHTTP(url),
              url.host.map(DeploymentPolicy.allowsPushService) == true else {
            task.cancel(); completionHandler(nil); return
        }
        completionHandler(request)
    }
}

public enum DeploymentHTTP {
    public static let gatewaySession = URLSession(configuration: .ephemeral,
                                                 delegate: GatewaySessionDelegate(), delegateQueue: nil)
    public static let session = URLSession(configuration: .ephemeral,
                                          delegate: DeploymentSessionDelegate(), delegateQueue: nil)
}
