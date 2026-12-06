import Foundation

enum OMEMOTrustChecks {
    static func run() {
        precondition(OMEMOTrustPolicy.activeStatuses(blind: true) == [0, 2, 4])
        precondition(OMEMOTrustPolicy.activeStatuses(blind: false) == [2, 4])
        for status in [-2, -1, 6, 100] {
            precondition(!OMEMOTrustPolicy.accepts(status: status, blind: true))
            precondition(!OMEMOTrustPolicy.accepts(status: status, blind: false))
        }
        for status in [0, 1] {
            precondition(OMEMOTrustPolicy.accepts(status: status, blind: true))
            precondition(!OMEMOTrustPolicy.accepts(status: status, blind: false))
        }
        for status in [2, 3, 4, 5] {
            precondition(OMEMOTrustPolicy.accepts(status: status, blind: true))
            precondition(OMEMOTrustPolicy.accepts(status: status, blind: false))
        }
        precondition(OMEMOTrustPolicy.covers(required: [1, 2, 3], available: [1, 2, 3, 4]))
        precondition(!OMEMOTrustPolicy.covers(required: [1, 2, 3], available: [1, 3]))
        precondition(!OMEMOTrustPolicy.covers(required: [1, 1], available: [1]), "Two accounts may use the same device ID, requiring two encrypted keys")
        precondition(OMEMOTrustPolicy.covers(required: [1, 1], available: [1, 1]))
        print("OMEMO trust policy passed: automatic acceptance, manual opt-out, explicit trust, verification, rejected keys and inactive status distinctions")
    }
}
