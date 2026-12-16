import AppKit

@MainActor
final class FixtureApp: NSObject, NSApplicationDelegate {
    let variant: String
    var windows: [NSWindow] = []
    var remaining: [NSWindow] = []
    init(_ variant: String) { self.variant = variant }
    var color: NSColor { variant == "A" ? .systemIndigo : .systemOrange }
    var name: String { "Badge \(variant)" }

    func iconSet(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for side in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = side * scale
                guard
                    let rep = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                    let context = NSGraphicsContext(bitmapImageRep: rep)
                else { throw CocoaError(.fileWriteUnknown) }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                let length = CGFloat(px)
                color.setFill()
                let area = NSRect(x: length * 0.05, y: length * 0.05, width: length * 0.9, height: length * 0.9)
                NSBezierPath(roundedRect: area, xRadius: length * 0.21, yRadius: length * 0.21).fill()
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: length * 0.68, weight: .bold),
                    .foregroundColor: NSColor.white,
                ]
                let text = variant as NSString
                let size = text.size(withAttributes: attrs)
                text.draw(
                    at: NSPoint(x: (length - size.width) / 2, y: (length - size.height) / 2),
                    withAttributes: attrs)
                NSGraphicsContext.restoreGraphicsState()
                let suffix = scale == 2 ? "@2x" : ""
                let file = url.appendingPathComponent("icon_\(side)x\(side)\(suffix).png")
                guard let encoded = rep.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try encoded.write(to: file)
            }
        }
    }
    func createWindows() {
        for i in 1...(variant == "A" ? 2 : 1) {
            let offset = (variant == "A" ? i : 3) * 48
            let window = NSWindow(
                contentRect: NSRect(x: 90 + offset, y: 90 + offset, width: 510, height: 315),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling]
            window.title = "\(name) ・ \(i)"
            window.backgroundColor = color
            let label = NSTextField(labelWithString: "\(variant)\(i)")
            label.font = .systemFont(ofSize: 100, weight: .heavy)
            label.textColor = .white
            label.translatesAutoresizingMaskIntoConstraints = false
            if let content = window.contentView {
                content.addSubview(label)
                NSLayoutConstraint.activate([
                    label.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                    label.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                ])
            }
            windows.append(window)
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let submenu = NSMenu()
        let parent = NSMenuItem()
        menu.addItem(parent)
        parent.submenu = submenu
        submenu.addItem(
            withTitle: "\(name) を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let windowMenu = NSMenu(title: "ウインドウ")
        let windowItem = NSMenuItem()
        menu.addItem(windowItem)
        windowItem.submenu = windowMenu
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu
        createWindows()
        for window in windows { window.makeKeyAndOrderFront(nil) }
        // Optional fixture-only integration test. Advance after each real AppKit transition.
        if let flag = CommandLine.arguments.firstIndex(of: "--fullscreen"),
            let value = CommandLine.arguments.dropFirst(flag + 1).first,
            let count = Int(value), (1...windows.count).contains(count)
        {
            remaining = Array(windows.reversed().prefix(count))
            for window in remaining {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(didEnter), name: NSWindow.didEnterFullScreenNotification,
                    object: window)
            }
            startNext()
        }
    }
    private func startNext() {
        guard !remaining.isEmpty else { return }
        let window = remaining.removeFirst()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
            window.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            }
        }
    }
    @objc func didEnter(_ notification: Notification) {
        let count = windows.filter { $0.styleMask.contains(.fullScreen) }.count
        print("fullscreen=\(count)")
        fflush(stdout)
        startNext()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let args = CommandLine.arguments
    if args.count == 4 && args[1] == "--icon" {
        do { try FixtureApp(args[2]).iconSet(at: URL(fileURLWithPath: args[3])) } catch { exit(1) }
        return
    }
    guard let bundle = Bundle.main.bundleIdentifier,
        ["local.spacebadges.test.a", "local.spacebadges.test.b"].contains(bundle)
    else { exit(2) }
    let fixture = FixtureApp(bundle.hasSuffix(".a") ? "A" : "B")
    if args.contains("--close-owned") {
        for instance in NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        where instance.processIdentifier != getpid()
            && instance.bundleURL?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
        {
            _ = instance.terminate()
        }
        return
    }
    if args.contains("--verify") {
        fixture.createWindows()
        let mine = NSRunningApplication.current
        let valid =
            mine.localizedName == fixture.name && mine.icon != nil
            && fixture.windows.allSatisfy {
                !$0.isVisible && $0.collectionBehavior.contains(.fullScreenPrimary)
            }
        print("fixture=\(fixture.variant) windows=\(fixture.windows.count) nameIconAndFlags=\(valid)")
        if !valid { exit(1) }
        return
    }
    app.setActivationPolicy(.regular)
    app.delegate = fixture
    withExtendedLifetime(fixture) { app.run() }
}
