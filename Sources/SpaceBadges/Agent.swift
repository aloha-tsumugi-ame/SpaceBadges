import AppKit
import ApplicationServices

@main
@MainActor
final class Agent: NSObject, NSApplicationDelegate, NSMenuDelegate {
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
            if !trusted {
                print("許可の確認には Finder から起動した本体、または bash scripts/run.sh --check を使ってください。")
                print("設定でオンの場合は SpaceBadges → オンでも未許可のとき を開いてください。")
            }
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
    private var testRecovery = 0
    lazy var accessHistory = AccessHistory(
        current: AccessHistory.fingerprint(), previous: UserDefaults.standard.data(forKey: AccessHistory.key))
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
    let recovery = NSMenuItem()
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
        menu.delegate = self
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
        add(recovery, "オンでも未許可のとき…", #selector(explainRecovery))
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

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu, !finished else { return }
        // The system switch may have changed since the last idle poll.
        let generation = engine.generation
        refresh(force: false)
        if generation != engine.generation { schedule(0.01) }
    }

    func updateMenu() {
        if replay { item.isVisible = false }
        let unknown = engine.latest?.unknown ?? 0
        stateLine.title =
            "SpaceBadges \(version) ・ \(NSScreen.screens.count)画面 ・ \(engine.phase.rawValue)　表示 \(presented)　未判定 \(unknown)"
        toggle.title = engine.enabled ? "一時停止" : "有効にする"
        permissionLine.title = "アクセシビリティ ・ " + (engine.trusted ? "許可済み" : "未許可")
        recovery.isHidden = engine.trusted
        recovery.isEnabled = !engine.trusted
        if !engine.trusted && accessHistory.changed {
            permissionLine.title = "アクセシビリティ ・ 未許可（以前の許可時と署名が異なります）"
        }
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

    @objc func explainRecovery() {
        check()
        guard !engine.trusted else { return }
        if testing {
            testRecovery += 1
            return
        }
        let alert = NSAlert()
        alert.messageText = "オンでも許可待ちが続く場合"
        let reason =
            accessHistory.changed
            ? "前回許可を確認したときと、アプリの署名条件が異なります。"
            : "更新後は、同じ場所にあるアプリでも古い版の許可が残ることがあります。"
        alert.informativeText = """
            \(reason)

            今起動している SpaceBadges \(version)
            \(Bundle.main.bundlePath)

            1. 「Finderで表示」でこのアプリを選択し、⌥⌘C でパスをコピーします。
            2. システム設定 → プライバシーとセキュリティ → アクセシビリティで、古い SpaceBadges の登録だけを「−」で外します。
            3. 「＋」→ ⌘⇧G でパスを貼り付け、このアプリを追加してオンにします。
            4. SpaceBadges →「許可を再確認」を選びます。

            ターミナルへの許可は不要です。設定を変更できない場合は管理者にご相談ください。
            """
        alert.addButton(withTitle: "Finderで表示")
        alert.addButton(withTitle: "閉じる")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
        check()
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
        execute(recovery)
        execute(recovery)
        let repeatable = testRecovery == 2 && !performance.isEnabled && !recovery.isHidden
        let once = testGuides == 1 && !guide.isEnabled
        execute(toggle)
        let paused =
            engine.phase == .disabled && renderer.visible == 0
            && item.button?.title == "SpaceBadges 一時停止"
        execute(toggle)
        let deniedAgain = engine.phase == .denied
        testTrusted = true
        menuWillOpen(menu)
        let immediatelyReady = performance.isEnabled && recovery.isHidden && !recovery.isEnabled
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
        let lost =
            engine.phase == .denied && renderer.visible == 0 && !performance.isEnabled
            && recovery.isEnabled && !recovery.isHidden
        let recoveryOK = repeatable && immediatelyReady && accessHistory.current != nil
        print("recovery=\(recoveryOK)")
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
            recoveryOK && settingsOK && detailsOK && initiallyDenied && once && paused && deniedAgain
            && restored
            && lost && passive
        print(
            "simulatedPermission=true guides=\(testGuides) pause=\(paused) resume=\(deniedAgain) restored=\(restored) loss=\(lost) passive=\(passive)"
        )
        execute(quit)
    }
}
