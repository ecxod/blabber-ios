import Foundation
import Martin

/// Public material only. No secret key, message or whole address book is sent.
final class OpenPGPKeyserverSearch {
    static let shared = OpenPGPKeyserverSearch()
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "blabber.openpgp.keyserverSearch") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "blabber.openpgp.keyserverSearch") }
    }
    private let queue = DispatchQueue(label: "de.xmpp.blabber.keyserver", qos: .utility)
    private var last: [String: Date] = [:]
    private var pending: [String: [() -> Void]] = [:]
    private var cooldown = Date.distantPast

    func search(account: String, jid: String, force: Bool = false, completion: @escaping () -> Void = {}) {
        let addresses = Array(LocalContactOverrides.shared.keySearchAddresses(account: account, jid: jid).prefix(8))
        let identity = ([account, jid] + addresses).joined(separator: "\u{0}")
        queue.async {
            guard Self.enabled, Date() >= self.cooldown else { completion(); return }
            if !force, let last = self.last[identity], Date().timeIntervalSince(last) < 6 * 3600 { completion(); return }
            if self.pending[identity] != nil { self.pending[identity]?.append(completion); return }
            self.pending[identity] = [completion]
            var active = true
            let deadline = Date().addingTimeInterval(30)
            func finish() {
                guard active else { return }
                active = false
                self.last[identity] = Date()
                let callbacks = self.pending.removeValue(forKey: identity) ?? []
                callbacks.forEach { $0() }
            }
            self.queue.asyncAfter(deadline: .now() + 30) { finish() }
            func lookup(_ index: Int) {
                guard active else { return }
                guard Date() < deadline, index < addresses.count, Self.enabled, Date() >= self.cooldown else { finish(); return }
                let address = addresses[index]
                let url = URL(string: "https://keys.openpgp.org/vks/v1/by-email/")!.appendingPathComponent(address)
                self.download(url) { data in
                    guard active, Date() < deadline else { finish(); return }
                    if let data = data, self.propose(data, account: account, jid: jid, address: address, fingerprint: nil) { lookup(index + 1) }
                    else { self.hkp(account: account, jid: jid, address: address, isActive: { active && Date() < deadline }) { lookup(index + 1) } }
                }
            }
            lookup(0)
        }
    }

    private func hkp(account: String, jid: String, address: String, isActive: @escaping () -> Bool, completion: @escaping () -> Void) {
        guard isActive(), Date() >= cooldown, Self.enabled else { completion(); return }
        var url = URLComponents(string: "https://keyserver.ubuntu.com/pks/lookup")!
        url.queryItems = [URLQueryItem(name: "op", value: "index"), URLQueryItem(name: "options", value: "mr"), URLQueryItem(name: "search", value: address)]
        // HKP endpoints decode form-style query strings: preserve literal '+'.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        download(url.url!) { data in
            guard isActive(), let data = data, let index = String(data: data, encoding: .utf8) else { completion(); return }
            let fingerprints = OpenPGPKeyserverIndex.fingerprints(index, address: address)
            func fetch(_ index: Int) {
                guard isActive(), index < fingerprints.count, Self.enabled, Date() >= self.cooldown else { completion(); return }
                var url = URLComponents(string: "https://keyserver.ubuntu.com/pks/lookup")!
                url.queryItems = [URLQueryItem(name: "op", value: "get"), URLQueryItem(name: "options", value: "mr"), URLQueryItem(name: "search", value: "0x" + fingerprints[index])]
                url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
                self.download(url.url!) { data in
                    if isActive(), let data = data { _ = self.propose(data, account: account, jid: jid, address: address, fingerprint: fingerprints[index]) }
                    fetch(index + 1)
                }
            }
            fetch(0)
        }
    }
    private func propose(_ data: Data, account: String, jid: String, address: String, fingerprint: String?) -> Bool {
        guard Self.enabled, AccountManager.getAccount(for: BareJID(account)) != nil,
              LocalContactOverrides.shared.keySearchAddresses(account: account, jid: jid).contains(address) else { return false }
        do {
            let legacy = try OpenPGPCrypto.execute(.init(operation: "inspectLegacy", key: data))
            guard legacy.canEncrypt, fingerprint == nil || legacy.fingerprint == fingerprint else { return false }
            let ox = try? OpenPGPCrypto.execute(.init(operation: "inspect", account: jid, key: data))
            guard ox != nil || (legacy.emails ?? []).contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) else { return false }
            try OpenPGPKeyStore.shared.suggest(ox ?? legacy, account: account, jid: jid, legacyOnly: ox == nil)
            return true
        } catch { return false }
    }
    private func download(_ url: URL, completion: @escaping (Data?) -> Void) {
        BoundedPublicKeyDownload.get(url) { data, status in
            self.queue.async {
                if status == 429 { self.cooldown = Date().addingTimeInterval(60) }
                completion(data)
            }
        }
    }
}

/// Bounded streaming prevents oversized keyserver responses from accumulating
/// in a dataTask buffer. Ephemeral requests don't persist cookies or searches.
private final class BoundedPublicKeyDownload: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate {
    private var session: URLSession?
    private var body = Data()
    private var status = 0
    private var callback: ((Data?, Int) -> Void)?
    static func get(_ url: URL, completion: @escaping (Data?, Int) -> Void) {
        guard url.scheme == "https", ["keys.openpgp.org", "keyserver.ubuntu.com"].contains(url.host?.lowercased() ?? "") else { completion(nil, 0); return }
        let task = BoundedPublicKeyDownload()
        task.callback = completion
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        config.urlCache = nil; config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10; config.timeoutIntervalForResource = 15
        let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
        task.session = URLSession(configuration: config, delegate: task, delegateQueue: queue)
        var request = URLRequest(url: url)
        request.setValue("application/pgp-keys, text/plain", forHTTPHeaderField: "Accept")
        task.session!.dataTask(with: request).resume()
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        completionHandler(status == 200 && response.expectedContentLength <= 512 * 1024 ? .allow : .cancel)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard body.count + data.count <= 512 * 1024 else { dataTask.cancel(); return }
        body.append(data)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let completion = self.callback
        self.callback = nil
        completion?(error == nil && status == 200 ? body : nil, status)
        body.resetBytes(in: body.startIndex..<body.endIndex)
        session.finishTasksAndInvalidate()
        self.session = nil
    }
}
