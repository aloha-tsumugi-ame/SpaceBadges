import AppKit
import ApplicationServices

@main
@MainActor
final class Agent: NSObject, NSApplicationDelegate {
    static let root =
        Bundle.main.bundleURL.pathExtension == "app"
        ? Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        : URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    static let local = root.appendingPathComponent(".local", isDirectory: true)
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        if args.contains("--check") || args.contains("--inspect") {
            let online = checkSession()
            let trusted = AXIsProcessTrusted()
            print("gui=\(online) screens=\(NSScreen.screens.count) trusted=\(trusted)")
            let screens = Screen.connected()
            if online, !screens.isEmpty {
                let sample = AXProbe(diagnostics: true, displays: screens.count).survey(
                    screens: screens, hosts: AXProbe.hostPIDs(), labels: .system())
                print(
                    "probe=\(sample.finding.rawValue) matched=\(sample.matched.count) unknown=\(sample.unknown)"
                )
                if args.contains("--inspect") {
                    let outside = sample.offTiles(NSEvent.mouseLocation, screens: screens)
                    print("noHover=\(outside) distinct=\(sample.distinct)")
                    let now = Self.now
                    var report = Diagnostic(mode: .readOnly, start: now)
                    report.record(
                        sample, at: now, offTiles: outside, plans: [], shown: [], pool: 0, query: 0, command: 0)
                    if let event = report.events.first, let data = try? JSONEncoder().encode(event) {
                        print(String(decoding: data, as: UTF8.self))
                    }
                }
            }
            return
        }
        if args.contains("--preview") {
            do {
                try FileManager.default.createDirectory(
                    at: local, withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
                try Preview.save(to: local.appendingPathComponent("preview.png"))
                print("preview=ok synthetic=11")
            } catch { print("preview=writeFailed") }
            return
        }
        let agent = Agent()
        application.delegate = agent
        withExtendedLifetime(agent) { application.run() }
    }

    let testing = CommandLine.arguments.contains("--control-test")
    let replay = CommandLine.arguments.contains("--diagnostic-test")
    private var testTrusted = false
    private var testGuides = 0
    private var testOK = false
    private let guideKey = "SpaceBadgesDidOfferPermission"
    var trusted: Bool { replay || (testing ? testTrusted : AXIsProcessTrusted()) }
    var guided: Bool { testing ? testGuides > 0 : UserDefaults.standard.bool(forKey: guideKey) }

    var appearance = Appearance.load()
    var actions: [(NSMenuItem, (Appearance) -> Bool, (inout Appearance) -> Void)] = []
    var engine = Engine()
    let renderer = Renderer()
    let queue = DispatchQueue(label: "local.spacebadges.read", qos: .userInitiated)
    let labels = Labels.system()
    var observedHosts: [Int32] = []
    var refreshHosts: TimeInterval = 0
    var timer: Timer?
    var watchdog: Timer?
    var inFlight = false
    var asleep = false
    var screenCheck: TimeInterval = 0
    var sessionActive = false
    var finished = false
    var diagnostic: Diagnostic?
    var deadline: Timer?
    var summary = ""
    var presented = 0
    var singleKey: (display: UInt32, apps: [String])?
    var item: NSStatusItem!
    let menu = NSMenu()
    let stateLine = NSMenuItem()
    let permissionLine = NSMenuItem()
    let toggle = NSMenuItem()
    let guide = NSMenuItem()
    let result = NSMenuItem()
    let displayResults = NSMenuItem()
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let recheck = NSMenuItem()
    let primary = NSMenuItem()
    let single = NSMenuItem()
    let performance = NSMenuItem()
    let stop = NSMenuItem()
    let quit = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.autoenablesItems = false
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "SpaceBadges"
        item.button?.toolTip = "SpaceBadges"
        item.menu = menu
        func add(_ item: NSMenuItem, _ title: String, _ action: Selector? = nil) {
            item.title = title
            item.target = self
            item.action = action
            item.isEnabled = action != nil
            menu.addItem(item)
        }
        add(stateLine, "SpaceBadges")
        add(toggle, "一時停止", #selector(toggleEnabled))
        if testing || replay { appearance = Appearance() }
        addAppearanceMenu()
        menu.addItem(.separator())
        add(permissionLine, "アクセシビリティ")
        add(guide, "許可を案内（初回のみ）…", #selector(offer))
        add(recheck, "許可を再確認", #selector(check))
        menu.addItem(.separator())
        add(primary, "診断開始（30秒）", #selector(startRead))
        add(single, "仮バッジ1枚（30秒）", #selector(startSingle))
        add(performance, "全件と性能を診断（30秒）", #selector(startPerformance))
        add(stop, "診断を終了", #selector(end))
        add(result, "診断未実施")
        add(displayResults, "画面ごとの診断結果")
        displayResults.isHidden = true
        menu.addItem(.separator())
        add(quit, "SpaceBadgesを終了", #selector(exitApp))
        quit.keyEquivalent = "q"
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            workspace.addObserver(self, selector: #selector(sleepNow), name: name, object: nil)
        }
        for name in [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            workspace.addObserver(self, selector: #selector(wakeNow), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(resetDisplay),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refresh(force: true)
        if testing {
            DispatchQueue.main.async { self.exerciseControls() }
        } else if replay {
            startRead()
        } else if CommandLine.arguments.contains("--read-only") {
            startRead()
        } else if CommandLine.arguments.contains("--single") {
            startSingle()
        } else if CommandLine.arguments.contains("--all") {
            startPerformance()
        } else {
            schedule(0.01)
        }
    }

    // Opening the running app from Finder is a fallback when macOS hides the status item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !testing, !replay, presented == 0 else { return false }
        check()
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return false
    }

    func updateMenu() {
        if replay { item.isVisible = false }
        let unknown = engine.latest?.unknown ?? 0
        stateLine.title =
            "SpaceBadges \(version) ・ \(NSScreen.screens.count)画面 ・ \(engine.phase.rawValue)　表示 \(presented)　未判定 \(unknown)"
        toggle.title = engine.enabled ? "一時停止" : "有効にする"
        permissionLine.title = "アクセシビリティ ・ " + (engine.trusted ? "許可済み" : "未許可")
        guide.isEnabled = !engine.trusted && !guided
        guide.toolTip = Bundle.main.bundlePath
        let status: String
        if !engine.enabled {
            status = " 一時停止"
        } else if !engine.trusted {
            status = " 許可待ち"
        } else {
            status = diagnostic == nil ? "" : " 診断中"
        }
        item.button?.title = "SpaceBadges" + status
        let ready = engine.ready && diagnostic == nil
        primary.isEnabled = ready
        single.isEnabled = ready
        performance.isEnabled = ready
        stop.isHidden = diagnostic == nil
        result.title =
            diagnostic.map { "\($0.mode.title) ・ 観測 \($0.events.count) 回" }
            ?? (summary.isEmpty ? "診断未実施" : summary)
    }

    func showDisplayResults(_ lines: [String]) {
        displayResults.isHidden = lines.isEmpty
        displayResults.isEnabled = !lines.isEmpty
        let details = NSMenu()
        details.autoenablesItems = false
        for text in lines {
            let line = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            line.isEnabled = false
            details.addItem(line)
        }
        displayResults.submenu = lines.isEmpty ? nil : details
    }

    @objc func offer() {
        guard !trusted, !guided else { return }
        if testing {
            testGuides += 1
            updateMenu()
            return
        }
        let alert = NSAlert()
        alert.messageText = "SpaceBadgesだけにアクセシビリティを許可"
        alert.informativeText = """
            システム設定 → プライバシーとセキュリティ → アクセシビリティ で、以下の SpaceBadges をオンにしてください。

            \(Bundle.main.bundlePath)

            その後、画面右上の「SpaceBadges」→「許可を再確認」を選びます。ターミナルへの許可は不要です。
            """
        alert.addButton(withTitle: "許可の案内を表示")
        alert.addButton(withTitle: "キャンセル")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        UserDefaults.standard.set(true, forKey: guideKey)
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        check()
    }

    @objc func toggleEnabled() {
        if diagnostic != nil { finishDiagnostic() }
        engine.configure(
            enabled: !engine.enabled, trusted: trusted, awake: sessionActive && !asleep, reset: true)
        invalidate()
        updateMenu()
        schedule(0.01)
    }
    @objc func check() {
        refresh(force: true)
        schedule(0.01)
    }
    @objc func sleepNow() {
        asleep = true
        if diagnostic != nil { finishDiagnostic() }
        refresh(force: true)
    }
    @objc func wakeNow() {
        asleep = false
        check()
    }
    @objc func resetDisplay() {
        renderer.reset()
        check()
    }
    @objc func startRead() { begin(.readOnly) }
    @objc func startSingle() { begin(.single) }
    @objc func startPerformance() { begin(.all) }
    @objc func end() {
        finishDiagnostic()
        schedule(0.01)
    }
    @objc func exitApp() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        finished = true
        timer?.invalidate()
        watchdog?.invalidate()
        if diagnostic != nil { finishDiagnostic() }
        engine.clear()
        renderer.reset()
        if testing { print("controls=\(testOK && renderer.visible == 0 ? "pass" : "fail") quit=observed") }
        NSStatusBar.system.removeStatusItem(item)
    }

    // Dispatch the real menu selectors inside a fresh instance. No OS permission prompt or AX access.
    func exerciseControls() {
        func execute(_ command: NSMenuItem) { menu.performActionForItem(at: menu.index(of: command)) }
        let initiallyDenied =
            engine.phase == .denied && renderer.visible == 0 && guide.isEnabled
            && item.button?.title == "SpaceBadges 許可待ち"
        execute(guide)
        offer()
        let once = testGuides == 1 && !guide.isEnabled
        execute(toggle)
        let paused =
            engine.phase == .disabled && renderer.visible == 0
            && item.button?.title == "SpaceBadges 一時停止"
        execute(toggle)
        let deniedAgain = engine.phase == .denied
        testTrusted = true
        execute(recheck)
        let restored =
            engine.ready && engine.phase == .idle && primary.isEnabled
            && item.button?.title == "SpaceBadges"
        diagnostic = Diagnostic(mode: .all, start: Self.now)
        updateMenu()
        let diagnosing = item.button?.title == "SpaceBadges 診断中"
        diagnostic = nil
        testTrusted = false
        execute(recheck)
        let lost = engine.phase == .denied && renderer.visible == 0
        let panel = Overlay()
        let passive =
            !panel.canBecomeKey && !panel.canBecomeMain && panel.ignoresMouseEvents && !panel.isVisible
        // Execute the actual submenu selectors without writing any user preferences.
        func choose(_ label: String) {
            guard let entry = actions.first(where: { $0.0.title == label })?.0, let submenu = entry.menu else {
                return
            }
            submenu.performActionForItem(at: submenu.index(of: entry))
        }
        choose("名前のみ")
        choose("大")
        choose("薄め（60%）")
        choose("同じアプリのときだけウインドウ名を表示")
        let changed = appearance == Appearance(content: .name, size: .large, background: .light, titles: true)
        choose("初期値に戻す")
        let settingsOK = changed && appearance == Appearance()
        showDisplayResults(["同時に展開を検出　最大 3画面", "画面1", "画面2", "画面3"])
        let hasDetails =
            displayResults.isEnabled && !displayResults.isHidden
            && displayResults.submenu?.numberOfItems == 4
            && stateLine.title.contains("\(NSScreen.screens.count)画面")
        showDisplayResults([])
        let detailsOK = hasDetails && displayResults.isHidden && displayResults.submenu == nil
        print(
            "settings=\(settingsOK) displayMenu=\(detailsOK) statusLabels=\(initiallyDenied && paused && restored && diagnosing)"
        )
        testOK =
            settingsOK && detailsOK && initiallyDenied && once && paused && deniedAgain && restored
            && lost && passive
        print(
            "simulatedPermission=true guides=\(testGuides) pause=\(paused) resume=\(deniedAgain) restored=\(restored) loss=\(lost) passive=\(passive)"
        )
        execute(quit)
    }
}
