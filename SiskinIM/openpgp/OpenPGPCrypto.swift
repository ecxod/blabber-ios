import Foundation
import Darwin
import BlabberOpenPGP

/// A narrow typed boundary to the pinned, locally linked GopenPGP implementation.
/// No keys, passwords or plaintext appear in command lines, logs or network calls.
enum OpenPGPCrypto {
    struct TransferKey: Decodable {
        let fingerprint: String
        let data: Data
        let isPrivate: Bool
        let identities: [String]
    }
    struct Key: Codable {
        var jid: String;
        var data: Data;
        var verified: Bool? = nil;
        var manuallyImported: Bool? = nil;
        var legacyOnly: Bool? = nil;
    }
    struct Request: Encodable {
        var operation: String;
        var account: String?;
        var sender: String?;
        var recipient: String?;
        var recipients: [String]?;
        var key: Data?;
        var secretKeys: [Data]?;
        var publicKeys: [Key]?;
        var password: String?;
        var data: Data?;
        var body: String?;
        var url: String?;
        var correction: String?;
        var addIdentity: Bool?;
        var verificationTime: Int64?;
    }
    struct Response: Decodable {
        var transferKeys: [TransferKey]?;
        var error: String?;
        var fingerprint: String?;
        var publicKey: Data?;
        var secretKey: Data?;
        var secretKeys: [Data]?;
        var publicKeys: [Key]?;
        var data: Data?;
        var body: String?;
        var url: String?;
        var correction: String?;
        var canEncrypt: Bool;
        var isPrivate: Bool?;
        var emails: [String]?;
        var signed: Bool?;
        enum CodingKeys: String, CodingKey { case error, fingerprint, publicKey, secretKey, secretKeys, publicKeys, data, body, url, correction, canEncrypt, isPrivate, emails, signed, transferKeys }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self);
            transferKeys = try c.decodeIfPresent([TransferKey].self, forKey: .transferKeys);
            error = try c.decodeIfPresent(String.self, forKey: .error);
            fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint);
            publicKey = try c.decodeIfPresent(Data.self, forKey: .publicKey);
            secretKey = try c.decodeIfPresent(Data.self, forKey: .secretKey);
            secretKeys = try c.decodeIfPresent([Data].self, forKey: .secretKeys);
            publicKeys = try c.decodeIfPresent([Key].self, forKey: .publicKeys);
            data = try c.decodeIfPresent(Data.self, forKey: .data);
            body = try c.decodeIfPresent(String.self, forKey: .body);
            url = try c.decodeIfPresent(String.self, forKey: .url);
            correction = try c.decodeIfPresent(String.self, forKey: .correction);
            canEncrypt = try c.decodeIfPresent(Bool.self, forKey: .canEncrypt) ?? false;
            isPrivate = try c.decodeIfPresent(Bool.self, forKey: .isPrivate);
            emails = try c.decodeIfPresent([String].self, forKey: .emails);
            signed = try c.decodeIfPresent(Bool.self, forKey: .signed);
        }
    }
    struct Failure: LocalizedError {
        let errorDescription: String?;
        init(_ text: String) { errorDescription = text }
    }
    static func execute(_ request: Request) throws -> Response {
        var input = try JSONEncoder().encode(request);
        defer { input.resetBytes(in: input.startIndex..<input.endIndex) };
        guard input.count <= 32 * 1024 * 1024 else { throw Failure("OpenPGP request too large") };
        let response = input.withUnsafeBytes { buffer -> UnsafeMutablePointer<CChar>? in
            BlabberPGPExecute(buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count));
        };
        guard let pointer = response else { throw Failure("OpenPGP operation failed") };
        defer { BlabberPGPFree(pointer) };
        let result = try JSONDecoder().decode(Response.self, from: Data(bytes: pointer, count: strlen(pointer)));
        if let message = result.error { throw Failure(message) };
        return result;
    }
}
