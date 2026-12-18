import ApplicationServices
import Foundation

// Fetch a button's geometry and labels together. Unsupported optional attributes
// are normal. A communication failure, however, must not turn a pair into a single.
struct TileSnapshot {
    static let keys = [
        kAXRoleAttribute, kAXIdentifierAttribute, kAXPositionAttribute, kAXSizeAttribute, "AXFrame",
        kAXTitleAttribute, kAXDescriptionAttribute, kAXSubroleAttribute, kAXWindowAttribute,
        "AXLinkedUIElements", "AXServesAsTitleForUIElements",
    ]
    let values: [String: AnyObject]
    init?(batch: [AnyObject]) {
        guard batch.count == Self.keys.count else { return nil }
        var fields = [String: AnyObject]()
        for (key, value) in zip(Self.keys, batch) {
            if value is NSNull { continue }
            if CFGetTypeID(value) == AXValueGetTypeID() {
                let ax = value as! AXValue
                if AXValueGetType(ax) == .axError {
                    var error = AXError.failure
                    guard AXValueGetValue(ax, .axError, &error),
                        error == .attributeUnsupported || error == .noValue || error == .notImplemented
                    else { return nil }
                    continue
                }
            }
            fields[key] = value
        }
        guard fields[kAXRoleAttribute] is String else { return nil }
        values = fields
    }
    func string(_ key: String) -> String { values[key] as? String ?? "" }

    static func capture(_ node: AXUIElement, timeout: Float) -> TileSnapshot? {
        AXUIElementSetMessagingTimeout(node, timeout)
        var output: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(
            node, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &output)
        guard status == .success, let batch = output as? [AnyObject] else { return nil }
        return TileSnapshot(batch: batch)
    }
}
