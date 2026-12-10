import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
struct DeploymentPolicyTests {
    static func main() {
        for domain in ["xmpp.de", "XMPP.DE", "jabber.de", "example.org", "other.xmpp.de", "127.0.0.1"] {
            precondition(DeploymentPolicy.allowsAccount(localPart: "christian", domain: domain))
        }
        for domain in ["xmpp.de.", "", "bad domain", "domain:5222", "name@domain.org", "domain.org/path", "domain..org", "-domain.org", "domain-.org"] {
            precondition(!DeploymentPolicy.allowsAccount(localPart: "christian", domain: domain), domain)
        }
        precondition(!DeploymentPolicy.allowsAccount(localPart: nil, domain: "xmpp.de"))
        precondition(!DeploymentPolicy.allowsAccount(localPart: "", domain: "xmpp.de"))

        precondition(DeploymentPolicy.allowsPushAccount(domain: "XMPP.DE"))
        precondition(!DeploymentPolicy.allowsPushAccount(domain: "jabber.de"), "Foreign login support must not imply deployed gateway support")
        precondition(DeploymentPolicy.allowsPushService("push-blabber.xmpp.de"))
        for jid in ["push.tigase.im", "push.xmpp.de", "xmpp.de", "other.xmpp.de", "push-blabber.xmpp.de/resource", "user@push-blabber.xmpp.de"] {
            precondition(!DeploymentPolicy.allowsPushService(jid), jid)
        }

        for address in ["https://files.example.org/upload", "https://127.0.0.1/", "https://xmpp.de/", "https://upload.xmpp.de/file", "https://push-blabber.xmpp.de/unregister-device/push-blabber.xmpp.de"] {
            precondition(DeploymentPolicy.allowsHTTP(URL(string: address)!), address)
        }
        for address in ["http://upload.xmpp.de/file", "https://xmpp.de@evil.test/", "https://evil.test@xmpp.de/",
                        "file:///tmp/image.png", "data:image/png;base64,abc"] {
            precondition(!DeploymentPolicy.allowsHTTP(URL(string: address)!), address)
        }

        // Media redirects may use other HTTPS hosts; insecure redirects remain forbidden.
        // Tasks stay suspended: these checks make no network requests.
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let initialURL = URL(string: "https://upload.xmpp.de/file")!
        let response = HTTPURLResponse(url: initialURL, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let delegate = DeploymentSessionDelegate()
        for address in ["https://upload.xmpp.de/next", "https://push.tigase.im/collect", "http://upload.xmpp.de/next"] {
            let request = URLRequest(url: URL(string: address)!)
            let task = session.dataTask(with: initialURL)
            var completed = false
            delegate.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request) { redirected in
                completed = true
                precondition((redirected != nil) == DeploymentPolicy.allowsHTTP(request.url!), address)
            }
            precondition(completed)
            task.cancel()
        }
        let gateway = GatewaySessionDelegate()
        for address in ["https://push-blabber.xmpp.de/next", "https://files.example.org/collect", "http://push-blabber.xmpp.de/next"] {
            let request = URLRequest(url: URL(string: address)!)
            let task = session.dataTask(with: initialURL)
            var completed = false
            gateway.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request) { redirected in
                completed = true
                precondition((redirected != nil) == (request.url!.scheme == "https" && request.url!.host == DeploymentPolicy.pushService))
            }
            precondition(completed); task.cancel()
        }
        print("Deployment policy checks passed (accounts, push, HTTP and redirects).")
    }
}
