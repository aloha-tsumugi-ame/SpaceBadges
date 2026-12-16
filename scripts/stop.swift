import AppKit

// Only address the project's exact, already-running bundle.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let executable = root.appendingPathComponent("dist/SpaceBadges.app/Contents/MacOS/SpaceBadges")
let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "local.spacebadges.agent")
    .filter { $0.executableURL?.resolvingSymlinksInPath() == executable.resolvingSymlinksInPath() }
guard agents.count <= 1 else {
    print("診断処理が終わってから再実行してください。")
    exit(1)
}
if let agent = agents.first {
    guard agent.terminate() else { exit(1) }
    let stop = Date(timeIntervalSinceNow: 4)
    while !agent.isTerminated && Date() < stop {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    if !agent.isTerminated {
        print("終了を確認できません。")
        exit(1)
    }
}
