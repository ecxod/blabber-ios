import Foundation

@main
struct AccountServerRemovalTests {
    enum SyntheticError: Error { case offline, keychain }

    static func main() {
        let jid = "anna@xmpp.de"
        let deletion = AccountServerRemoval()
        var remoteCalls = 0
        var localCalls = 0
        var callback: ((Result<Void, Error>) -> Void)?
        var outcomes = [Result<Void, AccountServerRemoval.Failure>]()
        func start(_ typed: String) {
            deletion.delete(account: jid, confirmation: typed, fromServer: {
                remoteCalls += 1
                callback = $0
            }, fromPhone: { localCalls += 1 }, completion: { outcomes.append($0) })
        }
        for typed in ["", "anna@", "other@xmpp.de", "anna@xmpp.de ", " anna@xmpp.de", "ANNA@xmpp.de", "anna@xmpp.de/iPhone"] {
            start(typed)
            guard case .failure(.confirmationMismatch) = outcomes.last! else { fatalError("Reject nonmatching JID") }
        }
        precondition(remoteCalls == 0 && localCalls == 0, "A mismatched confirmation must have no side effects")
        start(jid)
        precondition(remoteCalls == 1 && localCalls == 0 && deletion.phase == .requestingServer)
        let failedRun = callback!
        start(jid)
        guard case .failure(.alreadyStarted) = outcomes.last! else { fatalError("Block duplicate requests") }
        precondition(remoteCalls == 1 && localCalls == 0)
        failedRun(.failure(SyntheticError.offline))
        guard case .failure(.server) = outcomes.last! else { fatalError("Report server failure") }
        precondition(localCalls == 0 && deletion.phase == .idle, "Failure must preserve the phone account and allow retry")
        let completedBeforeLateReply = outcomes.count
        failedRun(.success(()))
        precondition(localCalls == 0 && outcomes.count == completedBeforeLateReply)
        start(jid)
        let retry = callback!
        precondition(remoteCalls == 2)
        failedRun(.success(()))
        precondition(localCalls == 0 && deletion.phase == .requestingServer, "A late reply from the old attempt must not remove credentials")
        retry(.success(()))
        precondition(localCalls == 1 && deletion.phase == .finished)
        guard case .success = outcomes.last! else { fatalError("Confirmed server deletion then removes the phone account") }
        let completedBeforeDuplicate = outcomes.count
        retry(.success(()))
        retry(.failure(SyntheticError.offline))
        precondition(localCalls == 1 && outcomes.count == completedBeforeDuplicate, "Consume replies once")
        start(jid)
        precondition(remoteCalls == 2 && localCalls == 1, "Never repeat a completed server deletion")

        let localFailure = AccountServerRemoval()
        var failedLocally = false
        localFailure.delete(account: jid, confirmation: jid, fromServer: { $0(.success(())) }, fromPhone: {
            throw SyntheticError.keychain
        }, completion: {
            if case .failure(.phone) = $0 { failedLocally = true }
        })
        precondition(failedLocally && localFailure.phase == .serverDeleted, "Keep the confirmed server result when local cleanup fails")
        localFailure.delete(account: jid, confirmation: jid, fromServer: { _ in fatalError("The server account is already deleted") }, fromPhone: {
            fatalError("Use the phone-only removal action to retry local cleanup")
        }, completion: {
            guard case .failure(.alreadyStarted) = $0 else { fatalError("Reject repeated server deletion") }
        })
        precondition(!AccountServerRemoval.confirmationMatches("", account: ""))
        print("Account server removal checks passed: exact confirmation, no side effects before confirmation, server failure preservation, retries, stale replies and local cleanup failures.")
    }
}
