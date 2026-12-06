import Foundation

@main
struct LocalContactOverridesTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);
        defer { try? FileManager.default.removeItem(at: directory) };
        let file = directory.appendingPathComponent("links.json");
        let store = LocalContactOverrides(file: file);
        precondition(!store.enabled && store.links.isEmpty, "Address book use must be opt-in");
        let first = LocalContactOverrides.Link(account: "one@xmpp.de", jid: "friend@example.org", name: "Local name", photo: Data([1, 2, 3]), emails: ["email@example.net"], xmppAddresses: ["different@example.org"]);
        let other = LocalContactOverrides.Link(account: "two@xmpp.de", jid: first.jid, name: "Other account", photo: nil);
        try store.setLink(first);
        try store.setLink(other);
        precondition(store.link(account: first.account, jid: first.jid) == nil, "Disabled snapshots must not leak into display");
        precondition(store.keySearchAddresses(account: first.account, jid: first.jid) == [first.jid], "Disabled address-book links must never be searched")
        try store.setEnabled(true);
        precondition(store.link(account: first.account, jid: first.jid) == first);
        precondition(store.link(account: other.account, jid: first.jid) == other, "Same JID must remain account-scoped");
        precondition(store.keySearchAddresses(account: first.account, jid: first.jid).first == first.jid, "The XMPP JID must precede email aliases in a bounded search")
        precondition(Set(store.keySearchAddresses(account: first.account, jid: first.jid)) == Set([first.jid, "email@example.net"]), "Search the JID and explicitly linked email")
        precondition(store.keySearchAddresses(account: other.account, jid: first.jid) == [first.jid], "A linked email must not leak into another account's lookup")
        let reopened = LocalContactOverrides(file: file);
        precondition(reopened.enabled && reopened.links.count == 2);
        precondition(reopened.link(account: first.account, jid: first.jid)?.emails == first.emails, "Linked addresses must survive restart")
        precondition(!LocalContactOverrides.validAddress("mail@example.net/extra") && !LocalContactOverrides.validAddress("mail @example.net"), "Reject resources and malformed search addresses")
        precondition(reopened.link(account: first.account, jid: first.jid)?.photo == first.photo);
        try store.setEnabled(false);
        precondition(store.link(account: first.account, jid: first.jid) == nil);
        precondition(store.link(account: first.account, jid: first.jid, includingDisabled: true) == first, "Turning off display must preserve removable links");
        try store.remove(account: first.account, jid: first.jid);
        precondition(store.links == [other], "Unlink must preserve another account's data");
        try store.remove(account: other.account);
        precondition(store.links.isEmpty);
        let invalid = LocalContactOverrides.Link(account: "", jid: first.jid, name: "", photo: nil);
        do { try store.setLink(invalid); fatalError("Invalid link accepted") } catch {};
        precondition(store.links.isEmpty);
        // A filesystem error must leave the previous in-memory display state intact.
        let blocked = directory.appendingPathComponent("not-a-directory");
        try Data().write(to: blocked);
        let failing = LocalContactOverrides(file: blocked.appendingPathComponent("links.json"));
        do { try failing.setEnabled(true); fatalError("Impossible save succeeded") } catch {};
        precondition(!failing.enabled);
        print("Local contact tests passed: opt-in, account isolation, persistence, disable/unlink, cleanup and failed-save rollback");
    }
}
