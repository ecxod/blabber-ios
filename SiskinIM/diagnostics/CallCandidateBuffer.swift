/// Used on the call's existing serial dispatchers/semaphore. Early ICE
/// candidates must survive until the associated session description is ready.
struct CallCandidateBuffer<Candidate> {
    private var values: [Candidate] = []
    var count: Int { values.count }

    @discardableResult
    mutating func append(_ candidate: Candidate) -> Bool {
        guard values.count < 256 else { return false }
        values.append(candidate)
        return true
    }

    mutating func drain(ready: Bool) -> [Candidate] {
        guard ready else { return [] }
        let result = values
        values.removeAll()
        return result
    }
}
