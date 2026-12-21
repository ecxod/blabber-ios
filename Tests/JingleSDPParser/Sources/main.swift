import Foundation
import Martin

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError(message) }
}

func fixture(video: Bool) -> String {
    let media = video ? "video" : "audio"
    var lines = ["v=0", "o=- 1 1 IN IP4 127.0.0.1", "s=-", "t=0 0",
                 "a=group:BUNDLE \(media)", "m=\(media) 9 UDP/TLS/RTP/SAVPF 96",
                 "c=IN IP4 0.0.0.0", "a=mid:\(media)", "a=sendrecv", "a=rtcp-mux",
                 "a=ice-ufrag:synthetic", "a=ice-pwd:synthetic-test-value-only",
                 "a=fingerprint:sha-256 00:11:22:33", "a=setup:actpass",
                 video ? "a=rtpmap:96 VP8/90000" : "a=rtpmap:96 opus/48000/2"]
    if video { lines.append("a=ssrc-group:FID 111 222") }
    lines += ["a=ssrc:111 cname:synthetic", "a=ssrc:111 msid:stream \(media)-track-0123"]
    if video { lines += ["a=ssrc:222 cname:synthetic", "a=ssrc:222 msid:stream video-track-0123"] }
    return lines.joined(separator: "\r\n")
}

func description(_ input: String) -> Jingle.RTP.Description {
    guard let (sdp, _) = SDP.parse(sdpString: input, creatorProvider: { _ in .initiator }, localRole: .initiator),
          let result = sdp.contents.first?.description as? Jingle.RTP.Description else {
        fatalError("Pinned production parser rejected synthetic SDP")
    }
    return result
}

func msid(_ source: Jingle.RTP.Description.SSRC) -> String? {
    source.parameters.first(where: { $0.key == "msid" })?.value
}

let broken = description(fixture(video: true) + "\r\n")
require(msid(broken.ssrcs.last!) == "stream video-track-012", "Pinned SDK no longer reproduces truncation; reassess adapter")

for video in [false, true] {
    for ending in ["", "\r\n", "\r\n\r\n", "\r\n\r\n\r\n"] {
        let input = fixture(video: video) + ending
        let result = description(JingleSDPParserInput.prepare(input))
        require(result.ssrcs.count == (video ? 2 : 1), "Source count changed")
        for source in result.ssrcs {
            require(msid(source) == "stream \(video ? "video" : "audio")-track-0123", "Last track ID was truncated")
        }
        if video {
            require(result.ssrcGroups.count == 1, "Retransmission grouping lost")
            require(result.ssrcGroups[0].semantics == "FID", "Retransmission semantics changed")
            require(result.ssrcGroups[0].sources == ["111", "222"], "Source IDs changed")
        }
    }
}
print("Pinned Martin 3.2.4 SDP parser PASS: truncation reproduced; production adapter preserves audio/video and FID track identities in 8 cases")
