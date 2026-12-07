import Foundation
import Martin

/// XEP-0145 notes belong to the authenticated account, never the contact's vCard.
enum RosterNotes {
    static let namespace = "storage:rosternotes"
    static let privateNamespace = "jabber:iq:private"

    enum Failure: LocalizedError {
        case invalidResponse
        case conflict

        var errorDescription: String? {
            switch self {
            case .invalidResponse:
                return NSLocalizedString("The server returned an invalid response for personal contact details.", comment: "private contact error")
            case .conflict:
                return NSLocalizedString("These personal contact details were changed on another device. Reload them before saving your changes.", comment: "private contact conflict")
            }
        }
    }

    static func text(in storage: Element, for jid: BareJID) -> String {
        note(in: storage, for: jid)?.value ?? ""
    }

    private static func note(in storage: Element, for jid: BareJID) -> Element? {
        storage.findChild { child in
            guard child.name == "note", child.xmlns == nil || child.xmlns == namespace,
                  let address = child.getAttribute("jid") else { return false }
            return JID(address).bareJid == jid
        }
    }

    static func replacing(_ storage: Element, for jid: BareJID, text: String, date: Date = Date()) -> Element {
        let updated = Element(element: storage)
        let previous = note(in: storage, for: jid)
        updated.removeChildren { child in
            guard child.name == "note", child.xmlns == nil || child.xmlns == namespace,
                  let address = child.getAttribute("jid") else { return false }
            return JID(address).bareJid == jid
        }
        // An empty note deletes only this contact's annotation.
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let note = previous.map { Element(element: $0) } ?? Element(name: "note")
            note.setAttribute("jid", value: jid.stringValue)
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            let timestamp = formatter.string(from: date)
            note.setAttribute("cdate", value: previous?.getAttribute("cdate") ?? timestamp)
            note.setAttribute("mdate", value: timestamp)
            note.value = text
            updated.addChild(note)
        }
        return updated
    }
}

/// Blabber-specific fields in XEP-0049; these are not part of XEP-0145/vCard.
struct PrivateContactDetails: Equatable {
    static let namespace = "urn:xmpp:blabber:private-contact-details:0"
    var phone = ""
    var email = ""
    var address = ""

    static func read(from storage: Element, for jid: BareJID) -> PrivateContactDetails {
        guard let contact = storage.findChild(where: { child in
            child.name == "contact" && (child.xmlns == nil || child.xmlns == namespace) && child.getAttribute("jid").map { JID($0).bareJid == jid } == true
        }) else { return PrivateContactDetails() }
        func value(_ name: String) -> String {
            contact.findChild { $0.name == name && ($0.xmlns == nil || $0.xmlns == namespace) }?.value ?? ""
        }
        return PrivateContactDetails(phone: value("phone"), email: value("email"), address: value("address"))
    }

    func replacing(in storage: Element, for jid: BareJID) -> Element {
        let updated = Element(element: storage)
        let matches: (Element) -> Bool = { child in
            child.name == "contact" && (child.xmlns == nil || child.xmlns == Self.namespace) && child.getAttribute("jid").map { JID($0).bareJid == jid } == true
        }
        let previous = storage.findChild(where: matches)
        let contact = previous.map { Element(element: $0) } ?? Element(name: "contact")
        updated.removeChildren(where: matches)
        contact.setAttribute("jid", value: jid.stringValue)
        contact.removeChildren { ["phone", "email", "address"].contains($0.name) && ($0.xmlns == nil || $0.xmlns == Self.namespace) }
        if !phone.isEmpty { contact.addChild(Element(name: "phone", cdata: phone)) }
        if !email.isEmpty { contact.addChild(Element(name: "email", cdata: email)) }
        if !address.isEmpty { contact.addChild(Element(name: "address", cdata: address)) }
        // Keep unknown extension fields even when our fields are cleared.
        if contact.hasChildren { updated.addChild(contact) }
        return updated
    }
}

final class RosterNotesService {
    typealias Send = (Iq, @escaping (Result<Iq, XMPPError>) -> Void) -> Void
    private let send: Send

    convenience init(client: XMPPClient) {
        self.init(send: { iq, completion in
            client.writer.write(iq, timeout: 15, completionHandler: completion)
        })
    }

    init(send: @escaping Send) { self.send = send }

    func load(completion: @escaping (Result<Element, Error>) -> Void) {
        load(root: "storage", namespace: RosterNotes.namespace, completion: completion)
    }

    func loadDetails(completion: @escaping (Result<Element, Error>) -> Void) {
        load(root: "contacts", namespace: PrivateContactDetails.namespace, completion: completion)
    }

    private func load(root: String, namespace: String, completion: @escaping (Result<Element, Error>) -> Void) {
        let iq = Iq()
        iq.type = .get
        let query = Element(name: "query", xmlns: RosterNotes.privateNamespace)
        query.addChild(Element(name: root, xmlns: namespace))
        iq.addChild(query)
        // Intentionally no 'to': private storage is on our own account.
        send(iq) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let response):
                guard let storage = response.findChild(name: "query", xmlns: RosterNotes.privateNamespace)?
                    .findChild(name: root, xmlns: namespace) else {
                    completion(.failure(RosterNotes.Failure.invalidResponse))
                    return
                }
                completion(.success(storage))
            }
        }
    }

    func save(_ text: String, for jid: BareJID, original: String, completion: @escaping (Result<Element, Error>) -> Void) {
        // Fetch the bundle again before writing so other contacts' notes and
        // changes made by another client since opening the editor survive.
        load { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let storage):
                let current = RosterNotes.text(in: storage, for: jid)
                guard current == original || current == text else {
                    completion(.failure(RosterNotes.Failure.conflict))
                    return
                }
                let updated = RosterNotes.replacing(storage, for: jid, text: text)
                self.store(updated, completion: completion)
            }
        }
    }

    func saveDetails(_ value: PrivateContactDetails, for jid: BareJID, original: PrivateContactDetails, completion: @escaping (Result<Element, Error>) -> Void) {
        loadDetails { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let storage):
                let current = PrivateContactDetails.read(from: storage, for: jid)
                guard current == original || current == value else {
                    completion(.failure(RosterNotes.Failure.conflict))
                    return
                }
                self.store(value.replacing(in: storage, for: jid), completion: completion)
            }
        }
    }

    private func store(_ storage: Element, completion: @escaping (Result<Element, Error>) -> Void) {
        let iq = Iq()
        iq.type = .set
        let query = Element(name: "query", xmlns: RosterNotes.privateNamespace)
        query.addChild(storage)
        iq.addChild(query)
        send(iq) { result in
            completion(result.map { _ in storage }.mapError { $0 as Error })
        }
    }
}
