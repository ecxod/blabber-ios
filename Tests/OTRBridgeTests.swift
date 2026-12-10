import Foundation

@main
struct OTRBridgeTests {
    static func main() throws {
        let alice = "bridge-alice@example.invalid"
        let bob = "bridge-bob@example.invalid"
        let a = try OTRCrypto.execute(.init(operation: "identity", account: alice))
        let b = try OTRCrypto.execute(.init(operation: "identity", account: bob))
        precondition(a.ownFingerprint?.count == 40 && b.ownFingerprint?.count == 40)
        func run(_ operation: String, aliceSide: Bool, message: String? = nil, secret: String? = nil) throws -> OTRCrypto.Response {
            try OTRCrypto.execute(.init(operation: operation, account: aliceSide ? alice : bob,
                                        peer: (aliceSide ? bob : alice) + "/fixture", epoch: "isolated-native-fixture",
                                        key: operation == "open" ? (aliceSide ? a.key : b.key) : nil,
                                        message: message, secret: secret.map { Data($0.utf8) }))
        }
        _ = try run("open", aliceSide: true); _ = try run("open", aliceSide: false)
        var queue = (try run("query", aliceSide: true).messages ?? []).map { (false, $0) }
        var steps = 0
        while !queue.isEmpty {
            steps += 1; precondition(steps < 50)
            let item = queue.removeFirst()
            let response = try run("receive", aliceSide: item.0, message: item.1)
            precondition(response.body == nil)
            queue += (response.messages ?? []).map { (!item.0, $0) }
        }
        let left = try run("status", aliceSide: true), right = try run("status", aliceSide: false)
        precondition(left.secure && right.secure && left.peerFingerprint == b.ownFingerprint && right.peerFingerprint == a.ownFingerprint)
        let text = "Native OTR: Grüße <b>plain text</b> 🐦"
        let sealed = try run("send", aliceSide: true, message: text)
        precondition(sealed.messages?.allSatisfy { OTRWirePolicy.isProtocol($0) && !$0.contains(text) } == true)
        var plaintext: String?
        for frame in sealed.messages ?? [] { plaintext = try run("receive", aliceSide: false, message: frame).body ?? plaintext }
        precondition(plaintext == text)
        _ = try run("end", aliceSide: true)
        var rejected = false
        do { _ = try run("send", aliceSide: true, message: "must not escape as plaintext") } catch { rejected = true }
        precondition(rejected)
        _ = try OTRCrypto.execute(.init(operation: "reset", account: alice))
        _ = try OTRCrypto.execute(.init(operation: "reset", account: bob))
        print("Native Swift/C/Go OTR checks passed: identity, live handshake, fingerprint binding, UTF-8 payload and no plaintext fallback.")
    }
}
