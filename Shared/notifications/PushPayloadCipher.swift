import Foundation
import CryptoKit

/// Push payloads contain AES-GCM ciphertext followed by its 16-byte authentication tag.
public enum PushPayloadCipher {
    public static func decrypt(iv: Data, key: Data, payload: Data) throws -> Data {
        guard iv.count == 12, key.count == 16, payload.count >= 16 else {
            throw CryptoKitError.incorrectParameterSize
        }
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv),
                                      ciphertext: payload.dropLast(16), tag: payload.suffix(16))
        return try AES.GCM.open(box, using: SymmetricKey(data: key))
    }
}
