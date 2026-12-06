import Foundation
import Combine

/// Local snapshots selected explicitly with Apple's contact picker. Never roster data.
final class LocalContactOverrides {
    struct Link: Codable, Equatable {
        let account: String;
        let jid: String;
        let name: String;
        let photo: Data?;
        let emails: [String]?;
        let xmppAddresses: [String]?;
        init(account: String, jid: String, name: String, photo: Data?, emails: [String]? = nil, xmppAddresses: [String]? = nil) {
            self.account = account; self.jid = jid; self.name = name; self.photo = photo
            self.emails = emails; self.xmppAddresses = xmppAddresses
        }
    }
    private enum ValidationError: Error { case invalidLink }
    private struct State: Codable {
        var enabled = false;
        var links: [Link] = [];
    }
    static let shared = LocalContactOverrides(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalContacts/links.json"));
    let changes = CurrentValueSubject<Int, Never>(0);
    private let file: URL;
    private let lock = NSLock();
    private var state: State;

    init(file: URL) {
        self.file = file;
        state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: file))) ?? State();
    }
    var enabled: Bool { locked { state.enabled } }
    var links: [Link] { locked { state.links } }
    func link(account: String, jid: String, includingDisabled: Bool = false) -> Link? {
        return locked {
            guard state.enabled || includingDisabled else { return nil };
            return state.links.first { $0.account == account && $0.jid == jid };
        };
    }
    static func validAddress(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        return value.utf8.count <= 512 && parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty
            && value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn: "/<>"))) == nil
    }
    func keySearchAddresses(account: String, jid: String) -> [String] {
        let emails = link(account: account, jid: jid)?.emails ?? []
        // The bounded search must always include the actual XMPP identity.
        let aliases = Set(emails.filter(Self.validAddress)).subtracting([jid]).sorted()
        return (Self.validAddress(jid) ? [jid] : []) + aliases
    }
    func setEnabled(_ value: Bool) throws { try update { $0.enabled = value } }
    func setLink(_ link: Link) throws {
        guard !link.account.isEmpty, !link.jid.isEmpty, !link.name.isEmpty,
              link.name.count <= 500, (link.photo?.count ?? 0) <= 512 * 1024,
              (link.emails?.count ?? 0) <= 32, (link.xmppAddresses?.count ?? 0) <= 32,
              (link.emails ?? []).allSatisfy(Self.validAddress), (link.xmppAddresses ?? []).allSatisfy(Self.validAddress) else {
            throw ValidationError.invalidLink;
        };
        try update {
            $0.links.removeAll { $0.account == link.account && $0.jid == link.jid };
            $0.links.append(link);
        };
    }
    func remove(account: String, jid: String? = nil) throws {
        try update { $0.links.removeAll { $0.account == account && (jid == nil || $0.jid == jid) } };
    }
    private func locked<T>(_ action: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() };
        return try action();
    }
    private func update(_ action: (inout State) -> Void) throws {
        try locked {
            var next = state;
            action(&next);
            let directory = file.deletingLastPathComponent();
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true);
            let data = try JSONEncoder().encode(next);
            #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]);
            #else
            try data.write(to: file, options: .atomic);
            #endif
            state = next;
        };
        changes.send(changes.value + 1);
    }
}
