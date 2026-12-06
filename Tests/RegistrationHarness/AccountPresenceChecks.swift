import Foundation
import Martin

enum AccountPresenceChecks {
    static func run() {
        let suite = "de.xmpp.blabber.test.presence." + UUID().uuidString
        let storage = UserDefaults(suiteName: suite)!
        defer { storage.removePersistentDomain(forName: suite) }
        let alice = BareJID("alice@example.test"), bob = BareJID("bob@example.test")
        precondition(AccountPresencePreferences.value(account: alice, storage: storage).availability == .appDefault)
        let value = AccountPresencePreferences.Value(availability: .away, message: "Away on this account only")
        AccountPresencePreferences.set(value, account: alice, storage: storage)
        precondition(AccountPresencePreferences.value(account: alice, storage: storage).message == value.message)
        precondition(AccountPresencePreferences.value(account: bob, storage: storage).message == nil)
        precondition(AccountPresencePreferences.value(account: bob, storage: storage).availability == .appDefault)
        precondition(AccountPresencePreferences.Availability.away.show == .away)
        precondition(AccountPresencePreferences.Availability.online.show == .online)
        print("Account presence preference checks passed: default, persistence and account isolation")
    }
}
