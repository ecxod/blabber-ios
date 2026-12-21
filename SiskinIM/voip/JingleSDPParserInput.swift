import Foundation

/// Keep the final attribute intact when passing WebRTC SDP to Martin 3.2.4.
enum JingleSDPParserInput {
    static func prepare(_ sdp: String) -> String {
        // Martin's parser drops two Swift Characters from the final media
        // section. CRLF is one Character, so a normally terminated SDP loses
        // the final character of its last attribute as well. Two empty line
        // terminators satisfy that parser without changing any attribute.
        if sdp.hasSuffix("\r\n\r\n") { return sdp }
        return sdp + (sdp.hasSuffix("\r\n") ? "\r\n" : "\r\n\r\n")
    }
}
