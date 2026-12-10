import Foundation
import Darwin
import BlabberOpenPGP

/// OTR shares the app's single Go runtime with OpenPGP. Never linked into extensions.
enum OTRCrypto {
    struct Request: Encodable {
        var operation: String
        var account: String
        var peer = ""
        var epoch = ""
        var key: Data?
        var message: String?
        var secret: Data?
        var question: String?
    }
    struct Response: Decodable {
        let error: String?
        let key: Data?
        let ownFingerprint: String?
        let peerFingerprint: String?
        let secure: Bool
        let messages: [String]?
        let body: String?
        let smp: String?
        let smpFingerprint: String?
        let question: String?
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { NSLocalizedString(message, comment: "OTR error") }
    }
    static func execute(_ request: Request) throws -> Response {
        var data = try JSONEncoder().encode(request)
        defer { data.resetBytes(in: data.startIndex..<data.endIndex) }
        guard data.count <= 256 * 1024 else { throw Failure(message: "OTR message is too large.") }
        let result = data.withUnsafeBytes { bytes in
            BlabberOTRExecute(bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count))
        }
        guard let pointer = result else { throw Failure(message: "OTR operation failed.") }
        defer { BlabberPGPFree(pointer) }
        let response = try JSONDecoder().decode(Response.self, from: Data(bytes: pointer, count: strlen(pointer)))
        if let error = response.error { throw Failure(message: error) }
        return response
    }
}
