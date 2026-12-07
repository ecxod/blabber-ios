import Foundation
import Security
import CryptoKit

/// Secret material stays in device-only Keychain entries. Public keys/trust are
/// local application data; retired secret keys are retained for archive recovery.
final class OpenPGPKeyStore {
    static let shared = OpenPGPKeyStore();
    static let changed = Notification.Name("BlabberOpenPGPKeysChanged");
    struct PublicKey: Codable {
        var account: String;
        var jid: String;
        var fingerprint: String;
        var data: Data;
        var trusted: Bool;
        var advertised: Bool;
        var canEncrypt: Bool;
        var verified: Bool? = nil;
        var manuallyImported: Bool? = nil;
        var legacyOnly: Bool? = nil;
        var serverProposal: Bool? = nil;
        // Legacy trusted entries were explicitly confirmed (or locally owned).
        var isVerified: Bool { verified ?? trusted }
    }
    enum Format: String, Codable { case ox, classic }
    struct PublishedKeyConflict: LocalizedError {
        let jid: String
        let deleted: [String]
        let selected: [String]
        let imported: [String]
        let format: Format
        var errorDescription: String? {
            String(format: NSLocalizedString("This contact still publishes deleted keys: %@. Selected keys for encryption: %@.", comment: "PGP conflict fingerprints"), deleted.joined(separator: ", "), selected.joined(separator: ", "))
        }
    }
    private struct Selection: Codable { let account: String; let jid: String; let format: Format; let fingerprints: [String] }
    private struct Account: Codable {
        var active: String?;
        var fingerprints: [String] = [];
        var archivedVersions: [String]?;
    }
    private struct State: Codable {
        var accounts: [String: Account] = [:];
        var publicKeys: [PublicKey] = [];
        var removedKeys: [RemovedKey]?;
        var selections: [Selection]?;
    }
    private struct RemovedKey: Codable {
        var account: String;
        var jid: String;
        var fingerprint: String;
        var advertised: Bool;
        var publicKey: PublicKey? = nil
    }
    struct MissingPublicKey: LocalizedError {
        let jid: String;
        var errorDescription: String? { NSLocalizedString("No public OpenPGP key is published for this contact.", comment: "") }
    }
    private let lock = NSRecursiveLock();
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenPGP/keys.json");
    private var state: State;
    private init() { state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: file))) ?? State() }

    private func locked<T>(_ action: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }; return try action();
    }
    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true);
        try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]);
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) };
    }
    private func query(account: String, fingerprint: String) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "OpenPGPKeychainAccessGroup") as? String,
              !group.isEmpty, !group.contains("$("), group.hasSuffix(".de.xmpp.blabber.openpgp") else {
            throw OpenPGPCrypto.Failure("OpenPGP Keychain access is not configured for this build");
        };
        return [kSecAttrAccessGroup as String: group, kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "de.xmpp.blabber.openpgp", kSecAttrAccount as String: account + "/" + fingerprint];
    }
    func secret(account: String, fingerprint: String) throws -> Data {
        var q = try query(account: account, fingerprint: fingerprint);
        q[kSecReturnData as String] = true;
        q[kSecMatchLimit as String] = kSecMatchLimitOne;
        var item: CFTypeRef?;
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            throw OpenPGPCrypto.Failure("OpenPGP private key is unavailable. Import your key backup.");
        };
        return data;
    }
    func active(account: String) -> String? { locked { state.accounts[account]?.active } }
    func fingerprints(account: String) -> [String] { locked { state.accounts[account]?.fingerprints ?? [] } }
    func removedFingerprints(account: String, jid: String) -> Set<String> {
        locked { Set((state.removedKeys ?? []).filter { $0.account == account && $0.jid == jid }.map { $0.fingerprint }) };
    }
    /// Remove one identity and every retained version of its private subkeys.
    /// The active key must be changed explicitly before it can be deleted.
    func remove(account: String, jid: String, fingerprint: String, includingPrivateKey: Bool = false) throws {
        try locked {
            let privateKey = jid == account && (state.accounts[account]?.fingerprints.contains(fingerprint) ?? false);
            guard !privateKey || includingPrivateKey else { throw OpenPGPCrypto.Failure("Confirm deletion of the private key first.") };
            guard !privateKey || state.accounts[account]?.active != fingerprint else {
                throw OpenPGPCrypto.Failure("Select another active private key before deleting this key.");
            };
            let previous = state;
            let removedPublic = state.publicKeys.last { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint } ?? (state.removedKeys ?? []).last { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint }?.publicKey
            let wasAdvertised = state.publicKeys.contains { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint && $0.advertised } || (state.removedKeys ?? []).contains { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint && $0.advertised };
            let versions = privateKey ? [fingerprint] + (state.accounts[account]?.archivedVersions ?? []).filter { $0.hasPrefix(fingerprint + "@") } : [];
            // Hold recoverable copies only while committing this local deletion.
            var deleted: [(String, Data)] = [];
            do {
                for version in versions {
                    var q = try query(account: account, fingerprint: version);
                    q[kSecReturnData as String] = true;
                    var item: CFTypeRef?;
                    let read = SecItemCopyMatching(q as CFDictionary, &item);
                    guard read == errSecSuccess || read == errSecItemNotFound else { throw OpenPGPCrypto.Failure("Could not read the private key for deletion.") };
                    let status = SecItemDelete(try query(account: account, fingerprint: version) as CFDictionary);
                    guard status == errSecSuccess || status == errSecItemNotFound else { throw OpenPGPCrypto.Failure("Could not delete the private key from Keychain.") };
                    if let data = item as? Data { deleted.append((version, data)) };
                };
                state.accounts[account]?.fingerprints.removeAll { privateKey && $0 == fingerprint };
                state.accounts[account]?.archivedVersions?.removeAll { privateKey && $0.hasPrefix(fingerprint + "@") };
                state.publicKeys.removeAll { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint };
                state.removedKeys = (state.removedKeys ?? []).filter { !($0.account == account && $0.jid == jid && $0.fingerprint == fingerprint) };
                state.removedKeys?.append(RemovedKey(account: account, jid: jid, fingerprint: fingerprint, advertised: wasAdvertised, publicKey: removedPublic));
                try save();
            } catch {
                state = previous;
                for (version, data) in deleted {
                    if var q = try? query(account: account, fingerprint: version) {
                        q[kSecValueData as String] = data;
                        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
                        SecItemAdd(q as CFDictionary, nil);
                    };
                };
                throw error;
            };
        };
    }
    func secrets(account: String) throws -> [Data] {
        let versions = locked { (state.accounts[account]?.archivedVersions ?? []) + (state.accounts[account]?.fingerprints ?? []) };
        return try versions.map { try secret(account: account, fingerprint: $0) };
    }
    func keys(account: String, jid: String) -> [PublicKey] {
        return locked { state.publicKeys.filter { $0.account == account && $0.jid == jid } };
    }
    func localPublicKeys(account: String) -> [PublicKey] {
        return locked {
            let local = Set(state.accounts[account]?.fingerprints ?? []);
            let versions = state.publicKeys.filter { $0.account == account && $0.jid == account && local.contains($0.fingerprint) };
            return Dictionary(grouping: versions, by: { $0.fingerprint }).values.compactMap { $0.last }
                .filter { $0.canEncrypt }.sorted { $0.fingerprint < $1.fingerprint };
        };
    }
    func trustedPublicKeys(account: String) -> [OpenPGPCrypto.Key] {
        return locked { state.publicKeys.filter { $0.account == account && $0.trusted }.map { .init(jid: $0.jid, data: $0.data, verified: $0.isVerified, manuallyImported: $0.manuallyImported == true, legacyOnly: $0.legacyOnly == true) } };
    }
    func activeSecret(account: String) throws -> Data {
        guard let fingerprint = active(account: account) else { throw OpenPGPCrypto.Failure("Create or import an OpenPGP key first.") };
        return try secret(account: account, fingerprint: fingerprint);
    }
    func addSecret(_ result: OpenPGPCrypto.Response, account: String, activate: Bool = true) throws {
        guard let fingerprint = result.fingerprint, let pub = result.publicKey, let secret = result.secretKey else { throw OpenPGPCrypto.Failure("Incomplete OpenPGP key") };
        try locked {
            if let old = try? self.secret(account: account, fingerprint: fingerprint), old != secret {
                // A primary fingerprint can stay the same while encryption
                // subkeys change. Retain every private-key version for archives.
                let hash = SHA256.hash(data: old).map { String(format: "%02x", $0) }.joined();
                let version = fingerprint + "@" + hash;
                var historic = try query(account: account, fingerprint: version);
                historic[kSecValueData as String] = old;
                historic[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
                let status = SecItemAdd(historic as CFDictionary, nil);
                guard status == errSecSuccess || status == errSecDuplicateItem else { throw OpenPGPCrypto.Failure("Could not retain the old private subkeys") };
                var item = state.accounts[account] ?? Account();
                if !(item.archivedVersions ?? []).contains(version) { item.archivedVersions = (item.archivedVersions ?? []) + [version] };
                state.accounts[account] = item;
            };
            let q = try query(account: account, fingerprint: fingerprint);
            let update = [kSecValueData as String: secret, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any];
            let status = SecItemUpdate(q as CFDictionary, update as CFDictionary);
            if status == errSecItemNotFound {
                guard SecItemAdd(q.merging(update) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw OpenPGPCrypto.Failure("Could not save the private key in Keychain") };
            } else if status != errSecSuccess { throw OpenPGPCrypto.Failure("Could not update the private key in Keychain") };
            var item = state.accounts[account] ?? Account();
            if !item.fingerprints.contains(fingerprint) { item.fingerprints.append(fingerprint) };
            if activate && result.canEncrypt { item.active = fingerprint };
            state.accounts[account] = item;
            state.removedKeys?.removeAll { $0.account == account && $0.jid == account && $0.fingerprint == fingerprint };
            retainPublicVersions(account: account, jid: account, fingerprint: fingerprint, replacing: pub);
            for i in state.publicKeys.indices where state.publicKeys[i].account == account && state.publicKeys[i].jid == account && state.publicKeys[i].fingerprint == fingerprint {
                state.publicKeys[i].trusted = true;
                state.publicKeys[i].verified = true;
            };
            state.publicKeys.append(PublicKey(account: account, jid: account, fingerprint: fingerprint, data: pub, trusted: true, advertised: result.canEncrypt, canEncrypt: result.canEncrypt, verified: true));
            try save();
        };
    }
    func discover(_ results: [OpenPGPCrypto.Response], account: String, jid: String) throws {
        try locked {
            for index in (state.removedKeys ?? []).indices where state.removedKeys?[index].account == account && state.removedKeys?[index].jid == jid {
                state.removedKeys?[index].advertised = false;
            };
            for index in state.publicKeys.indices where state.publicKeys[index].account == account && state.publicKeys[index].jid == jid {
                state.publicKeys[index].advertised = false;
            };
            for result in results {
                guard let fingerprint = result.fingerprint, let data = result.publicKey else { throw OpenPGPCrypto.Failure("Invalid public key discovery result") };
                if let index = state.removedKeys?.firstIndex(where: { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint }) {
                    state.removedKeys?[index].advertised = true;
                    continue;
                };
                let old = state.publicKeys.last { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint };
                retainPublicVersions(account: account, jid: jid, fingerprint: fingerprint, replacing: data);
                // Discovery has already validated the PEP fingerprint, XMPP UID
                // and self-signature. Accept the publication without requiring
                // a manual comparison; do not claim that comparison took place.
                state.publicKeys.append(PublicKey(account: account, jid: jid, fingerprint: fingerprint, data: data, trusted: true, advertised: true, canEncrypt: result.canEncrypt, verified: old?.isVerified ?? false, manuallyImported: old?.manuallyImported));
            };
            try save();
        };
    }
    func importPublic(_ result: OpenPGPCrypto.Response, account: String, jid: String, manuallyImported: Bool = true, legacyOnly: Bool = false) throws {
        guard let fingerprint = result.fingerprint, let data = result.publicKey else { throw OpenPGPCrypto.Failure("Invalid public key") };
        try locked {
            let old = state.publicKeys.last { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint };
            let wasAdvertised = (state.removedKeys ?? []).contains { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint && $0.advertised };
            state.removedKeys?.removeAll { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint };
            retainPublicVersions(account: account, jid: jid, fingerprint: fingerprint, replacing: data);
            state.publicKeys.append(PublicKey(account: account, jid: jid, fingerprint: fingerprint, data: data, trusted: true, advertised: old?.advertised ?? wasAdvertised, canEncrypt: result.canEncrypt, verified: old?.isVerified ?? false, manuallyImported: manuallyImported, legacyOnly: legacyOnly, serverProposal: false));
            try save();
        };
    }
    func suggest(_ result: OpenPGPCrypto.Response, account: String, jid: String, legacyOnly: Bool) throws {
        guard let fingerprint = result.fingerprint, let data = result.publicKey, result.canEncrypt else { return }
        try locked {
            guard !state.publicKeys.contains(where: { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint }),
                  !(state.removedKeys ?? []).contains(where: { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint }) else { return }
            state.publicKeys.append(PublicKey(account: account, jid: jid, fingerprint: fingerprint, data: data, trusted: false, advertised: false, canEncrypt: true, verified: false, manuallyImported: false, legacyOnly: legacyOnly, serverProposal: true))
            try save()
        }
    }
    func acceptSuggestion(account: String, jid: String, fingerprint: String) throws {
        try locked {
            for i in state.publicKeys.indices where state.publicKeys[i].account == account && state.publicKeys[i].jid == jid && state.publicKeys[i].fingerprint == fingerprint && state.publicKeys[i].serverProposal == true {
                state.publicKeys[i].trusted = true
                state.publicKeys[i].verified = false
                state.publicKeys[i].manuallyImported = true
                state.publicKeys[i].serverProposal = false
            }
            try save()
        }
    }
    func legacyRecipients(account: String, jid: String) throws -> [OpenPGPCrypto.Key] {
        try selectedRecipients(account: account, jid: jid, format: .classic)
    }
    func explicitSelection(account: String, jid: String, format: Format) -> [String] {
        locked { (state.selections ?? []).first { $0.account == account && $0.jid == jid && $0.format == format }?.fingerprints ?? [] }
    }
    func chooseRecipients(account: String, jid: String, format: Format, fingerprints: [String]) throws {
        try locked {
            guard jid != account, !fingerprints.isEmpty, Set(fingerprints).count == fingerprints.count else { throw OpenPGPCrypto.Failure("Invalid public key selection") }
            let available = keys(account: account, jid: jid).filter { $0.trusted && $0.canEncrypt && $0.serverProposal != true && (format == .classic || $0.legacyOnly != true) }
            guard fingerprints.allSatisfy({ fp in available.contains { $0.fingerprint == fp } }) else { throw OpenPGPCrypto.Failure("The selected OpenPGP keys cannot encrypt new messages.") }
            let previous = state
            state.selections = (state.selections ?? []).filter { !($0.account == account && $0.jid == jid && $0.format == format) }
            state.selections?.append(Selection(account: account, jid: jid, format: format, fingerprints: fingerprints.sorted()))
            do { try save() } catch { state = previous; throw error }
        }
    }
    /// Restore public material only. Private keys and personal verification are
    /// never recreated. Old deletions without cached public data are refetched.
    func restorePublished(account: String, jid: String, fingerprints: [String], format: Format) throws {
        try locked {
            guard jid != account else { throw OpenPGPCrypto.Failure("Import your private key backup to restore an own key.") }
            let previous = state
            for removed in state.removedKeys ?? [] where removed.account == account && removed.jid == jid && fingerprints.contains(removed.fingerprint) {
                if var key = removed.publicKey {
                    key.trusted = true; key.verified = false; key.advertised = removed.advertised
                    key.serverProposal = false
                    state.publicKeys.append(key)
                }
            }
            state.removedKeys?.removeAll { $0.account == account && $0.jid == jid && fingerprints.contains($0.fingerprint) }
            state.selections?.removeAll { $0.account == account && $0.jid == jid && $0.format == format }
            do { try save() } catch { state = previous; throw error }
        }
    }
    private func selectedRecipients(account: String, jid: String, format: Format) throws -> [OpenPGPCrypto.Key] {
        try locked {
            let local = jid == account ? Set(state.accounts[account]?.fingerprints ?? []) : []
            let versions = keys(account: account, jid: jid).filter { $0.serverProposal != true && (format == .classic || $0.legacyOnly != true) }
            let latest = Dictionary(grouping: versions, by: { $0.fingerprint }).values.compactMap { $0.last }
            let imported = latest.filter { $0.manuallyImported == true && $0.trusted && $0.canEncrypt }.map { $0.fingerprint }.sorted()
            let deleted = (state.removedKeys ?? []).filter { $0.account == account && $0.jid == jid && $0.advertised }.map { $0.fingerprint }.sorted()
            let pin = (state.selections ?? []).first { $0.account == account && $0.jid == jid && $0.format == format }
            let selected: [PublicKey]
            if let pin = pin, jid != account {
                selected = latest.filter { pin.fingerprints.contains($0.fingerprint) }
                guard selected.count == pin.fingerprints.count else { throw OpenPGPCrypto.Failure("A deliberately selected OpenPGP key is missing. Import it again or change the selection in PGP properties.") }
            } else {
                if jid != account && !deleted.isEmpty {
                    throw PublishedKeyConflict(jid: jid, deleted: deleted, selected: imported, imported: imported, format: format)
                }
                let published = latest.filter { $0.advertised }
                let fallback = latest.filter { $0.manuallyImported == true }
                let chosen = format == .classic ? latest.filter { $0.advertised || $0.manuallyImported == true } : (published.isEmpty ? fallback : published)
                selected = latest.filter { key in chosen.contains { $0.fingerprint == key.fingerprint } || (local.contains(key.fingerprint) && key.canEncrypt) }
            }
            guard !selected.isEmpty else { throw MissingPublicKey(jid: jid) }
            guard selected.allSatisfy({ $0.trusted && $0.canEncrypt }) else { throw OpenPGPCrypto.Failure("The selected OpenPGP keys cannot encrypt new messages.") }
            return selected.sorted { $0.fingerprint < $1.fingerprint }.map { .init(jid: jid, data: $0.data, legacyOnly: $0.legacyOnly) }
        }
    }

    private func retainPublicVersions(account: String, jid: String, fingerprint: String, replacing data: Data) {
        state.publicKeys.removeAll { $0.account == account && $0.jid == jid && $0.fingerprint == fingerprint && $0.data == data };
        for i in state.publicKeys.indices where state.publicKeys[i].account == account && state.publicKeys[i].jid == jid && state.publicKeys[i].fingerprint == fingerprint {
            state.publicKeys[i].advertised = false;
        };
    }
    func setVerification(account: String, jid: String, fingerprint: String, value: Bool) throws {
        try locked {
            for index in state.publicKeys.indices where state.publicKeys[index].account == account && state.publicKeys[index].jid == jid && state.publicKeys[index].fingerprint == fingerprint {
                state.publicKeys[index].trusted = true;
                state.publicKeys[index].verified = value;
                if value && state.publicKeys[index].serverProposal == true {
                    state.publicKeys[index].serverProposal = false
                    state.publicKeys[index].manuallyImported = true
                }
            };
            try save();
        };
    }
    func activate(account: String, fingerprint: String) throws {
        try locked {
            guard state.accounts[account]?.fingerprints.contains(fingerprint) == true,
                  keys(account: account, jid: account).contains(where: { $0.fingerprint == fingerprint && $0.canEncrypt }) else {
                throw OpenPGPCrypto.Failure("This private key cannot encrypt new messages");
            };
            _ = try secret(account: account, fingerprint: fingerprint);
            state.accounts[account]?.active = fingerprint;
            try save();
        };
    }
    func recipients(account: String, jid: String) throws -> [OpenPGPCrypto.Key] {
        try selectedRecipients(account: account, jid: jid, format: .ox)
    }
}
