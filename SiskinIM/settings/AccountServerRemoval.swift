import Foundation

/// The server must acknowledge deletion before local credentials are removed.
/// Callers dispatch network replies to the main thread. Tests inject both operations.
final class AccountServerRemoval {
    enum Phase { case idle, requestingServer, serverDeleted, finished }
    enum Failure: Error {
        case confirmationMismatch, alreadyStarted
        case server(Error), phone(Error)
    }

    private(set) var phase: Phase = .idle
    private var generation = UUID()

    static func confirmationMatches(_ entered: String, account: String) -> Bool {
        !account.isEmpty && entered == account
    }

    func delete(account: String, confirmation: String,
                fromServer: (@escaping (Result<Void, Error>) -> Void) -> Void,
                fromPhone: @escaping () throws -> Void,
                completion: @escaping (Result<Void, Failure>) -> Void) {
        precondition(Thread.isMainThread)
        guard phase == .idle else { completion(.failure(.alreadyStarted)); return }
        guard Self.confirmationMatches(confirmation, account: account) else {
            completion(.failure(.confirmationMismatch)); return
        }
        generation = UUID()
        let run = generation
        phase = .requestingServer
        fromServer { [self] result in
            precondition(Thread.isMainThread)
            guard generation == run, phase == .requestingServer else { return }
            switch result {
            case .failure(let error):
                phase = .idle
                completion(.failure(.server(error)))
            case .success:
                phase = .serverDeleted
                do {
                    try fromPhone()
                    phase = .finished
                    completion(.success(()))
                } catch {
                    completion(.failure(.phone(error)))
                }
            }
        }
    }
}
