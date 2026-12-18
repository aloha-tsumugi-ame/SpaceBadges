import CryptoKit
import Foundation
import Security

// The fingerprint is only a hint for recovery. It never grants access and it
// cannot tell us what is stored in System Settings. Only AX determines trust.
struct AccessHistory {
    static let key = "SpaceBadgesLastAllowedRequirement"
    let current: Data?
    private(set) var previous: Data?

    var changed: Bool {
        guard let current, let previous else { return false }
        return current != previous
    }

    mutating func observe(trusted: Bool, save: (Data) -> Void) {
        guard trusted, let current, current != previous else { return }
        previous = current
        save(current)
    }

    // Compare the designated requirement, not the binary hash. With a stable
    // signing identity the executable may change without breaking continuity.
    static func fingerprint() -> Data? {
        let flags = SecCSFlags(rawValue: 0)
        var running: SecCode?
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var bytes: CFData?
        guard SecCodeCopySelf(flags, &running) == errSecSuccess, let running,
            SecCodeCopyStaticCode(running, flags, &code) == errSecSuccess, let code,
            SecCodeCopyDesignatedRequirement(code, flags, &requirement) == errSecSuccess, let requirement,
            SecRequirementCopyData(requirement, flags, &bytes) == errSecSuccess, let bytes
        else { return nil }
        return Data(SHA256.hash(data: bytes as Data))
    }
}
