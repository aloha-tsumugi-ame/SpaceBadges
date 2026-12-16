import ApplicationServices
import Foundation

// Do not ask for window names on the desktop. Only inspect a window whose owner and
// AXFullScreen state have already been proven. A failed catalog must not block direct matches.
struct FullScreenWindows {
    let deadline: TimeInterval

    func collect(_ apps: [Candidate]) -> [FullScreenWindow]? {
        let stop = min(deadline - 0.02, ProcessInfo.processInfo.systemUptime + 0.075)
        var owners: [FullScreenWindow] = []
        var incomplete = false
        func read(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
            guard ProcessInfo.processInfo.systemUptime < stop else {
                incomplete = true
                return nil
            }
            AXUIElementSetMessagingTimeout(el, 0.010)
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(el, key as CFString, &value)
            if status == .cannotComplete || status == .apiDisabled { incomplete = true }
            return status == .success ? value : nil
        }
        for candidate in apps {
            if incomplete { return nil }
            let app = AXUIElementCreateApplication(candidate.pid)
            guard let windows = read(app, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            guard windows.count <= 128 else { return nil }
            for element in windows {
                if incomplete { return nil }
                var pid: pid_t = 0
                guard AXUIElementGetPid(element, &pid) == .success, pid == candidate.pid,
                    read(element, "AXFullScreen") as? Bool == true,
                    let title = read(element, kAXTitleAttribute) as? String, !title.isEmpty
                else { continue }
                owners.append(FullScreenWindow(owner: candidate.app, title: title))
            }
        }
        return incomplete ? nil : owners
    }
}
