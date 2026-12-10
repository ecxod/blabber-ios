import Foundation

@main
struct OTRWirePolicyTests {
    static func main() {
        let account = "alice@example.org"
        let peer = "bob@example.org/desktop"
        for wire in ["?OTRv23?", "?OTR?", "?OTR:AAED.", "?OTR,1,2,abc,", "?OTR|abcd1234|1234abcd,1,2,x,", "?OTR Error: unreadable"] {
            precondition(OTRWirePolicy.isProtocol(wire))
        }
        for text in [nil, "", "I read about ?OTRv3? today", "ordinary text"] as [String?] { precondition(!OTRWirePolicy.isProtocol(text)) }
        precondition(OTRWirePolicy.advertisedBody("hello" + OTRWirePolicy.whitespaceBase + OTRWirePolicy.whitespaceV2 + OTRWirePolicy.whitespaceV3) == "hello")
        precondition(OTRWirePolicy.advertisedBody("hello" + OTRWirePolicy.whitespaceBase + OTRWirePolicy.whitespaceV3 + OTRWirePolicy.whitespaceV2) == "hello")
        precondition(OTRWirePolicy.advertisedBody("hello \t") == nil)
        precondition(OTRWirePolicy.advertisedBody("hello" + OTRWirePolicy.whitespaceBase) == nil)
        precondition(OTRWirePolicy.canProcess(live: true, archived: false, carbon: false, group: false, from: peer, account: account))
        for condition in 0..<4 {
            precondition(!OTRWirePolicy.canProcess(live: condition != 0, archived: condition == 1, carbon: condition == 2, group: condition == 3, from: peer, account: account))
        }
        for invalid in ["bob@example.org", "bob@example.org/", "alice@example.org/other-device", "bob@example.org/phone\n"] {
            precondition(!OTRWirePolicy.fullPeer(invalid, account: account))
        }
        precondition(OTRWirePolicy.formattedFingerprint("0123456789abcdef") == "0123 4567 89AB CDEF")
        print("OTR wire checks passed: full-JID binding, live one-to-one sessions, archive/carbon rejection and whitespace discovery.")
    }
}
