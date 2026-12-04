import Foundation
import CryptoKit

@main
struct PushPayloadCipherTests {
    static func main() throws {
        // NIST AES-128-GCM vector: 16 zero bytes, zero key and 12-byte zero IV.
        let key = Data(repeating: 0, count: 16)
        let iv = Data(repeating: 0, count: 12)
        let hex = "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf"
        precondition(hex.count % 2 == 0, "Invalid test vector encoding")
        let bytes = stride(from: 0, to: hex.count, by: 2).map { offset -> UInt8 in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
        }
        let payload = Data(bytes)
        let plaintext = try PushPayloadCipher.decrypt(iv: iv, key: key, payload: payload)
        precondition(plaintext == Data(repeating: 0, count: 16))
        var tampered = payload
        tampered[tampered.count - 1] ^= 1
        for invalid in [tampered, Data(payload.dropLast()), Data(payload.prefix(8)), Data()] {
            do {
                _ = try PushPayloadCipher.decrypt(iv: iv, key: key, payload: invalid)
                fatalError("An invalid payload was accepted")
            } catch {}
        }
        do {
            _ = try PushPayloadCipher.decrypt(iv: iv, key: Data(repeating: 1, count: 16), payload: payload)
            fatalError("A wrong key was accepted")
        } catch {}
        print("Push cipher checks passed (NIST vector, tampering, truncation and wrong key).")
    }
}
