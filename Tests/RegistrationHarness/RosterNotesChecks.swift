import Foundation
import Martin

enum RosterNotesChecks {
    static func run() {
        let alice = BareJID("alice@example.test")
        let bob = BareJID("bob@example.test")
        let empty = Element(name: "storage", xmlns: RosterNotes.namespace)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = RosterNotes.replacing(empty, for: alice, text: "Met at the conference\nLikes <XMPP> & privacy", date: start)
        let creation = first.findChild(name: "note")!.getAttribute("cdate")
        precondition(empty.getChildren().isEmpty, "Updating notes must not mutate the loaded snapshot")
        precondition(first.stringValue.contains("&lt;XMPP&gt; &amp; privacy"), "Notes must be XML escaped")
        let both = RosterNotes.replacing(first, for: bob, text: "Another contact", date: start)
        let updated = RosterNotes.replacing(both, for: alice, text: "Updated note", date: start.addingTimeInterval(60))
        precondition(updated.getChildren(name: "note").count == 2)
        precondition(updated.findChild(where: { $0.getAttribute("jid") == alice.stringValue })!.getAttribute("cdate") == creation)
        precondition(RosterNotes.text(in: updated, for: bob) == "Another contact")
        precondition(RosterNotes.text(in: both, for: alice) != "Updated note")
        let removed = RosterNotes.replacing(updated, for: alice, text: " \n")
        precondition(removed.getChildren(name: "note").count == 1)
        precondition(RosterNotes.text(in: removed, for: bob) == "Another contact")

        let contacts = Element(name: "contacts", xmlns: PrivateContactDetails.namespace)
        let details = PrivateContactDetails(phone: "+49 123 456", email: "friend@example.test", address: "Example Street 1\n12345 Example Town")
        let ownFields = details.replacing(in: contacts, for: alice)
        let otherFields = PrivateContactDetails(phone: "+40 123", email: "", address: "").replacing(in: ownFields, for: bob)
        precondition(PrivateContactDetails.read(from: otherFields, for: alice) == details)
        precondition(PrivateContactDetails.read(from: otherFields, for: bob).phone == "+40 123")
        let contact = otherFields.findChild(where: { $0.getAttribute("jid") == alice.stringValue })!
        contact.addChild(Element(name: "future-field", cdata: "keep this"))
        let cleared = PrivateContactDetails().replacing(in: otherFields, for: alice)
        precondition(PrivateContactDetails.read(from: cleared, for: alice) == PrivateContactDetails())
        precondition(cleared.findChild(where: { $0.getAttribute("jid") == alice.stringValue })?.findChild(name: "future-field")?.value == "keep this")
        precondition(PrivateContactDetails.read(from: cleared, for: bob).phone == "+40 123")

        func response(_ payload: Element) -> Iq {
            let iq = Iq()
            iq.type = .result
            iq.addChild(Element(name: "query", xmlns: RosterNotes.privateNamespace, children: [payload]))
            return iq
        }
        var calls = 0
        var finished = false
        let service = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.to == nil, "Private data must never be addressed to the contact")
            let query = iq.findChild(name: "query", xmlns: RosterNotes.privateNamespace)!
            precondition(query.findChild(name: "storage", xmlns: RosterNotes.namespace) != nil)
            if iq.type == .get {
                complete(.success(response(both)))
            } else {
                precondition(iq.type == .set)
                let payload = query.firstChild()!
                precondition(RosterNotes.text(in: payload, for: bob) == "Another contact", "Re-fetch and merge must preserve other contacts")
                precondition(RosterNotes.text(in: payload, for: alice) == "New note")
                complete(.success(Iq()))
            }
        })
        service.save("New note", for: alice, original: RosterNotes.text(in: both, for: alice)) { result in
            guard case .success = result else { preconditionFailure("Valid note save failed") }
            finished = true
        }
        precondition(finished && calls == 2, "Saving must read the latest bundle before a write")

        calls = 0
        let conflicted = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.type == .get, "Conflicts must not overwrite remote changes")
            complete(.success(response(updated)))
        })
        conflicted.save("My draft", for: alice, original: RosterNotes.text(in: both, for: alice)) { result in
            guard case .failure(let error) = result, let failure = error as? RosterNotes.Failure, case .conflict = failure else {
                preconditionFailure("Must detect a note changed on another device")
            }
        }
        precondition(calls == 1)

        calls = 0
        let failedRead = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.type == .get, "A failed read must never become an empty overwrite")
            complete(.failure(.feature_not_implemented))
        })
        failedRead.save("Draft", for: alice, original: "") { result in
            guard case .failure = result else { preconditionFailure("Read errors must propagate") }
        }
        precondition(calls == 1)

        calls = 0
        let malformed = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.type == .get)
            complete(.success(Iq()))
        })
        malformed.save("Draft", for: alice, original: "") { result in
            guard case .failure = result else { preconditionFailure("Missing storage must not count as an empty result") }
        }
        precondition(calls == 1)

        calls = 0
        let detailService = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.to == nil)
            let payload = iq.findChild(name: "query", xmlns: RosterNotes.privateNamespace)!.firstChild()!
            precondition(payload.name == "contacts" && payload.xmlns == PrivateContactDetails.namespace)
            if iq.type == .get { complete(.success(response(otherFields))) }
            else {
                precondition(PrivateContactDetails.read(from: payload, for: bob).phone == "+40 123")
                precondition(PrivateContactDetails.read(from: payload, for: alice).address == "New address")
                complete(.success(Iq()))
            }
        })
        var changed = details
        changed.address = "New address"
        detailService.saveDetails(changed, for: alice, original: details) { result in
            guard case .success = result else { preconditionFailure("Private detail save failed") }
        }
        precondition(calls == 2)

        calls = 0
        let detailConflict = RosterNotesService(send: { iq, complete in
            calls += 1
            precondition(iq.type == .get)
            complete(.success(response(otherFields)))
        })
        detailConflict.saveDetails(changed, for: alice, original: PrivateContactDetails()) { result in
            guard case .failure(let error) = result, let failure = error as? RosterNotes.Failure, case .conflict = failure else {
                preconditionFailure("Private detail conflicts must preserve the remote fields")
            }
        }
        precondition(calls == 1)

        var writeFailed = false
        let deniedWrite = RosterNotesService(send: { iq, complete in
            if iq.type == .get { complete(.success(response(empty))) }
            else { complete(.failure(XMPPError.forbidden())) }
        })
        deniedWrite.save("Draft", for: alice, original: "") { result in
            if case .failure = result { writeFailed = true }
        }
        precondition(writeFailed, "A rejected write must not be reported as saved")
        print("Private contact data checks passed: XEP-0145, own-account IQs, escaping, deletion, dates, bundle merge, conflicts, failed reads and separate private fields")
    }
}
