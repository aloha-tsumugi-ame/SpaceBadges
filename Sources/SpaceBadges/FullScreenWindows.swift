import ApplicationServices
import Foundation

// A slow process must not prevent checking other owners. Keep the completeness
// flag: an unqualified title is insufficient if the catalog is partial.
struct WindowCatalog {
    var windows: [FullScreenWindow] = []
    var complete = true
}

struct FullScreenWindows {
    let deadline: TimeInterval

    func collect(_ apps: [Candidate]) -> WindowCatalog {
        let stop = min(deadline - 0.025, ProcessInfo.processInfo.systemUptime + 0.085)
        var result = WindowCatalog()
        var failed = false
        func read(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
            let remaining = stop - ProcessInfo.processInfo.systemUptime
            guard remaining > 0.001 else {
                failed = true
                return nil
            }
            AXUIElementSetMessagingTimeout(el, Float(min(0.010, remaining)))
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(el, key as CFString, &value)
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
            for element in windows {
                if failed { break }
                var pid: pid_t = 0
                guard AXUIElementGetPid(element, &pid) == .success, pid == candidate.pid else {
                    failed = true
                    break
                }
                guard read(element, "AXFullScreen") as? Bool == true,
                    let title = read(element, kAXTitleAttribute) as? String, !title.isEmpty
                else { continue }
                result.windows.append(FullScreenWindow(owner: candidate.app, title: title))
            }
            if failed { result.complete = false }
        }
        return result
    }
}
