import AppKit

// Explicit, short test of our own NSPanel presence. No window titles, pixels or AX strings.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let executable = root.appendingPathComponent("dist/SpaceBadges.app/Contents/MacOS/SpaceBadges")
let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "local.spacebadges.agent")
    .filter { $0.executableURL?.resolvingSymlinksInPath() == executable.resolvingSymlinksInPath() }
guard agents.count == 1, let agent = agents.first else {
    print("本体1個だけを起動してから再実行してください。")
    exit(1)
}
let limit = min(30, max(0, Double(CommandLine.arguments.dropFirst().first ?? "0") ?? 0))
let start = ProcessInfo.processInfo.systemUptime
var last = ""
var samples = 0
var focused = 0

repeat {
    let t = ProcessInfo.processInfo.systemUptime - start
    guard !agent.isTerminated else {
        print("本体が終了しました。")
        exit(1)
    }
    let list =
        (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []).filter {
            $0[kCGWindowOwnerPID as String] as? Int32 == agent.processIdentifier
                && $0[kCGWindowLayer as String] as? Int == NSWindow.Level.statusBar.rawValue
        }
    let frames = list.compactMap { row -> CGRect? in
        guard row[kCGWindowIsOnscreen as String] as? Bool == true,
            let rect = row[kCGWindowBounds as String] as? NSDictionary
        else { return nil }
        return CGRect(dictionaryRepresentation: rect)
    }.sorted { $0.minX < $1.minX }
    samples += 1
    if agent.isActive { focused += 1 }
    let pointer = NSEvent.mouseLocation
    let outside = !NSScreen.screens.contains { display in
        display.frame.contains(pointer) && pointer.y >= display.frame.maxY - display.frame.height * 0.23
    }
    let state = "visible=\(frames.count) allocated=\(list.count) pointerOutsideTop=\(outside)"
    if last != state {
        print("ms=\(Int(t*1000)) \(state)")
        if limit == 0 {
            for frame in frames { print("panel \(frame)") }
        }
        fflush(stdout)
        last = state
    }
    if limit > 0 { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08)) }
} while ProcessInfo.processInfo.systemUptime - start < limit
print("samples=\(samples) agentActiveSamples=\(focused)")
