import AppKit

extension Agent {
    func invalidate() {
        timer?.invalidate()
        timer = nil
        engine.clear()
        renderer.hide()
        presented = 0
        refreshHosts = 0
    }
    func refresh(force: Bool) {
        if force || Self.now >= screenCheck {
            sessionActive = checkSession()
            screenCheck = Self.now + 1
        }
        let before = engine.generation
        engine.configure(
            enabled: engine.enabled, trusted: trusted, awake: sessionActive && !asleep, reset: force)
        if before != engine.generation {
            if !testing && !replay {
                accessHistory.observe(trusted: engine.trusted) {
                    UserDefaults.standard.set($0, forKey: AccessHistory.key)
                }
            }
            if !engine.ready && diagnostic != nil { finishDiagnostic() }
            invalidate()
            updateMenu()
        }
    }
    private func once(_ seconds: TimeInterval, _ action: @escaping @MainActor (Agent) -> Void) -> Timer {
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.finished { action(self) } }
        }
        RunLoop.main.add(next, forMode: .common)
        return next
    }
    func schedule(_ seconds: TimeInterval) {
        timer?.invalidate()
        guard !finished, !testing, !asleep, !inFlight else { return }
        timer = once(seconds) { $0.tick() }
    }

    func begin(_ mode: Mode) {
        refresh(force: true)
        guard engine.ready, diagnostic == nil else {
            if replay {
                print("replay=noSession")
                exitApp()
                return
            }
            summary = "診断には許可と有効化が必要です"
            updateMenu()
            schedule(1)
            return
        }
        singleKey = nil
        showDisplayResults([])
        diagnostic = Diagnostic(mode: mode, start: Self.now)
        deadline = once(30) { $0.end() }
        updateMenu()
        schedule(0.01)
    }
    func finishDiagnostic() {
        guard let current = diagnostic else { return }
        deadline?.invalidate()
        deadline = nil
        diagnostic = nil
        singleKey = nil
        invalidate()
        let report = current.report(now: Self.now)
        showDisplayResults(report.displaySummary)
        let unknown = report.samples.filter { $0.finding == .expanded }.map(\.unknown).max() ?? 0
        summary =
            "観測 \(report.samples.count)回 ・ 最大一致 \(report.peakMatched) ・ 非ホバー \(report.peakNoHoverApps)アプリ ・ 未判定最大 \(unknown)"
        if replay {
            let valid =
                report.durationMS >= 29900 && report.peakNoHoverApps == 11
                && report.samples.allSatisfy { $0.displayed == 0 } && renderer.allocated == 0
            print(
                "replay=\(valid ? "pass" : "incomplete") durationMS=\(report.durationMS) samples=\(report.samples.count) peak=\(report.peakMatched) panels=\(renderer.allocated)"
            )
            DispatchQueue.main.async { self.exitApp() }
            return
        }
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?.appendingPathComponent("SpaceBadges", isDirectory: true)
            let saved = try Diagnostic.save(report, to: Self.local, fallback: support)
            if saved != Self.local { summary += " ・ Application Support に保存" }
        } catch {
            summary += " ・ 保存失敗"
        }
        updateMenu()
    }
    func tick() {
        refresh(force: false)
        let screens = Screen.connected()
        guard engine.ready, !inFlight, !screens.isEmpty else {
            if presented > 0 {
                invalidate()
                updateMenu()
            }
            schedule(1.5)
            return
        }
        if replay {
            guard let diagnostic else {
                exitApp()
                return
            }
            let f = Fixture()
            let elapsed = Self.now - diagnostic.start
            let sample = (2..<25).contains(elapsed) ? f.row() : Sample(finding: .idle)
            apply(Survey(sample), on: [f.screen], token: engine.generation, start: Self.now, detected: Self.now)
            return
        }
        if Self.now >= refreshHosts {
            observedHosts = AXProbe.hostPIDs()
            refreshHosts = Self.now + (observedHosts.isEmpty ? 1 : 5)
        }
        let token = engine.generation
        let busy = diagnostic != nil
        let titles = appearance.titles && appearance.content != .icon
        let start = Self.now
        inFlight = true
        watchdog = once(AXProbe.budget(diagnostics: busy, displays: screens.count) + 0.075) { owner in
            if owner.inFlight && owner.engine.generation == token {
                owner.invalidate()
                owner.updateMenu()
            }
        }
        queue.async { [weak self, observedHosts, labels] in
            let sample = AXProbe(diagnostics: busy, displays: screens.count, titles: titles).survey(
                screens: screens, hosts: observedHosts, labels: labels)
            let detected = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                self?.apply(sample, on: screens, token: token, start: start, detected: detected)
            }
        }
    }
    private func apply(
        _ sample: Survey, on screens: [Screen], token: UInt64, start: TimeInterval, detected: TimeInterval
    ) {
        watchdog?.invalidate()
        inFlight = false
        guard !finished else { return }
        refresh(force: false)
        if let diagnostic, !diagnostic.active(Self.now) { finishDiagnostic() }
        guard replay || Screen.sameConfiguration(screens, Screen.connected()) else {
            resetDisplay()
            return
        }
        guard Self.now - detected < 0.12, engine.consume(sample, generation: token) else {
            renderer.hide()
            presented = 0
            schedule(0.04)
            return
        }
        let plans = sample.badges(on: screens, settings: appearance)
        let offTiles =
            replay
            || diagnostic != nil && sample.offTiles(NSEvent.mouseLocation, screens: screens)
        var selected: [Badge] = []
        if !replay && engine.phase == .expanded {
            switch diagnostic?.mode {
            case .readOnly: break
            case .single:
                if singleKey == nil && offTiles && sample.distinct >= 2 && sample.matched.count >= 2,
                    let first = plans.first
                {
                    singleKey = (first.display, first.apps.map(\.bundle))
                }
                if let singleKey,
                    let badge = plans.first(where: {
                        $0.display == singleKey.display && $0.apps.map(\.bundle) == singleKey.apps
                    })
                {
                    selected = [badge]
                }
            case .all, nil: selected = plans
            }
        } else {
            singleKey = nil
        }
        let shown = renderer.draw(selected)
        let issued = Self.now
        presented = shown.count
        diagnostic?.record(
            sample, at: issued, offTiles: offTiles, plans: plans, shown: shown,
            pool: renderer.allocated, query: detected - start, command: issued - detected,
            panelCheck: renderer.panelCheck)
        updateMenu()
        let fast = diagnostic != nil || [.expanded, .collapsed, .noList, .noRows].contains(sample.finding)
        let period = fast ? 0.10 : 0.32
        schedule(max(0.025, period - (Self.now - start)))
    }
}
