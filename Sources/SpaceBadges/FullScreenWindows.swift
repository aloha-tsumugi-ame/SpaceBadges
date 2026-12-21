import ApplicationServices
import Foundation

// A slow process must not prevent checking other owners. Keep the completeness
// flag: an unqualified title is insufficient if the catalog is partial.
struct WindowCatalog {
    var windows: [FullScreenWindow] = []
    var complete = true
    // Transient PID keys never leave this observation.
    var lookup: [pid_t: WindowLookup] = [:]
}

enum WindowLookup: String, Codable {
    case empty, notFullScreen, missingAttribute, incomplete, available
}

struct FullScreenWindows {
    let deadline: TimeInterval

    typealias ReadAttribute = (AXUIElement, String, Float) -> (AXError, CFTypeRef?)

    static func query(_ element: AXUIElement, _ key: String, _ timeout: Float) -> (AXError, CFTypeRef?)
    {
        AXUIElementSetMessagingTimeout(element, timeout)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, key as CFString, &value)
        return (status, value)
    }

    func collect(
        _ apps: [Candidate], screens: [Screen], repeatedLabels: [UInt32: Set<String>],
        query: ReadAttribute = FullScreenWindows.query
    ) -> WindowCatalog {
        let stop = min(deadline - 0.025, ProcessInfo.processInfo.systemUptime + 0.085)
        var result = WindowCatalog()
        var failed = false
        var geometryRequests = [(Range<Int>, [AXUIElement])]()
        var limit = stop
        func read(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
            let remaining = limit - ProcessInfo.processInfo.systemUptime
            guard remaining > 0.001 else {
                failed = true
                return nil
            }
            let (status, value) = query(el, key, Float(min(0.010, remaining)))
            if status != .success && status != .attributeUnsupported && status != .noValue {
                failed = true
            }
            return status == .success ? value : nil
        }
        for candidate in apps {
            guard ProcessInfo.processInfo.systemUptime < stop else {
                result.complete = false
                break
            }
            failed = false
            let app = AXUIElementCreateApplication(candidate.pid)
            guard let windows = read(app, kAXWindowsAttribute) as? [AXUIElement], windows.count <= 128 else {
                result.complete = false
                continue
            }
            let first = result.windows.count
            var full = [AXUIElement]()
            var ownerComplete = true
            for element in windows {
                if failed { break }
                var pid: pid_t = 0
                guard AXUIElementGetPid(element, &pid) == .success, pid == candidate.pid else {
                    failed = true
                    break
                }
                guard let fullscreen = read(element, "AXFullScreen") as? Bool else {
                    ownerComplete = false
                    continue
                }
                guard fullscreen else { continue }
                guard let title = read(element, kAXTitleAttribute) as? String, !title.isEmpty else {
                    ownerComplete = false
                    continue
                }
                full.append(element)
                result.windows.append(FullScreenWindow(owner: candidate.app, title: title))
            }
            if failed {
                result.complete = false
            } else if windows.isEmpty {
                result.lookup[candidate.pid] = .empty
            } else if !full.isEmpty {
                result.lookup[candidate.pid] = .available
            } else {
                result.lookup[candidate.pid] = ownerComplete ? .notFullScreen : .missingAttribute
            }
            guard !failed, ownerComplete, full.count >= 2, !repeatedLabels.isEmpty else { continue }
            let indices = first..<result.windows.count
            let names = Set(result.windows[indices].map(\.title))
            if repeatedLabels.values.contains(where: { names.intersection($0).count >= 2 }) {
                geometryRequests.append((indices, full))
            }
        }
        // A partial catalog may need independent display evidence. Gather it last
        // so additional reads never displace the ordinary title/ambiguity checks.
        guard !result.complete, !geometryRequests.isEmpty else { return result }
        limit = min(deadline - 0.005, ProcessInfo.processInfo.systemUptime + 0.020)
        for (indices, elements) in geometryRequests {
            failed = false
            var displays = [UInt32]()
            for element in elements {
                guard ProcessInfo.processInfo.systemUptime < limit,
                    let rect = AXProbe.geometry({ read(element, $0) }), !failed,
                    let id = Screen.fullScreenOwner(of: rect, among: screens)
                else { break }
                displays.append(id)
            }
            guard displays.count == indices.count else { continue }
            for (index, id) in zip(indices, displays) { result.windows[index].display = id }
        }
        return result
    }
}
