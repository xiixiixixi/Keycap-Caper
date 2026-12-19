import AppKit

// Use a hidden panel and synthetic browser geometry. No live pages, device
// events or application preferences are involved.
@main
struct BrowserReadingTests {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let screen = NSScreen.main!.visibleFrame
        let home = CGPoint(x: (screen.midX - 160).rounded(), y: (screen.minY + 30).rounded())
        let suite = "org.keycapcaper.reading-tests." + UUID().uuidString
        let settings = UserDefaults(suiteName: suite)!
        defer { settings.removePersistentDomain(forName: suite) }
        settings.set(NSStringFromPoint(home), forKey: "petOrigin")
        settings.set(false, forKey: "rascalWalks")
        let panel = NSPanel(contentRect: CGRect(origin: home, size: CatArt.size),
                            styleMask: .borderless, backing: .buffered, defer: false)
        let view = PetView(frame: CGRect(origin: .zero, size: CatArt.size))
        panel.contentView = view
        view.character = .rascal
        let page = BrowserWindow(id: 1, frame: screen.insetBy(dx: 40, dy: 150))
        var current: BrowserWindow? = page
        var probes = 0
        var cursor = CGPoint(x: screen.midX, y: screen.midY)
        let start = ProcessInfo.processInfo.systemUptime
        var time = start
        let placement = PetPlacement(panel: panel, view: view, defaults: settings,
                                     frontBrowser: { probes += 1; return current }, pointer: { cursor },
                                     clock: { time })
        view.onReturnToDesk = { placement.returnToDesk() }
        placement.restore()
        func tick(_ t: Double, allowed: Bool = true) {
            time = start + t
            placement.tick(at: time, allowTravel: allowed)
            precondition(!panel.isVisible && settings.string(forKey: "petOrigin").map(NSPointFromString) == home)
            if view.perched {
                precondition(panel.frame.origin == PetShelf.readingOrigin(window: current!.frame, screens: [screen]))
            } else { precondition(panel.frame.origin == home) }
        }

        // The browser can be behind a different application. Ignore panels,
        // minimised/off-desktop windows, and select the topmost usable browser.
        func row(_ owner: pid_t, _ id: CGWindowID, _ frame: CGRect, layer: Int = 0) -> [String: Any] {
            [kCGWindowOwnerPID as String: owner, kCGWindowNumber as String: id,
             kCGWindowLayer as String: layer, kCGWindowAlpha as String: 1.0,
             kCGWindowBounds as String: ["X": frame.minX, "Y": screen.maxY - frame.maxY,
                                          "Width": frame.width, "Height": frame.height]]
        }
        func first(_ rows: [[String: Any]]) -> BrowserWindow? {
            BrowserWindow.firstVisible(in: rows, owners: [2, 3], top: screen.maxY, screens: [screen],
                                       pointer: cursor)
        }
        let otherApp = row(1, 40, screen)
        let popup = row(2, 41, screen, layer: 12)
        let outside = row(2, 42, page.frame.offsetBy(dx: screen.width, dy: 0))
        let tiny = row(3, 43, CGRect(x: screen.midX, y: screen.midY, width: 80, height: 50))
        let tab = row(2, 1, page.frame)
        let second = row(3, 2, screen)
        precondition(first([otherApp, popup, outside, tiny]) == nil)
        precondition(first([otherApp, tab])?.acceptsPageTurn == false)
        precondition(first([tab, otherApp])?.acceptsPageTurn == true)
        cursor = CGPoint(x: screen.minX + 2, y: screen.minY + 2)
        precondition(first([tab])?.acceptsPageTurn == false)
        cursor = CGPoint(x: screen.midX, y: screen.midY)
        current = first([otherApp, popup, outside, tiny, tab, second])
        precondition(current?.id == 1 && current?.frame == page.frame)
        tick(0)
        precondition(view.perched)
        tick(100)
        tick(250)
        precondition(view.perched)

        // Switching apps, changing windows and page navigation are not typing.
        current = first([second, tab])
        precondition(current?.id == 2)
        tick(250.3)
        for (label, code) in [("⌘", 55), ("⇥", 48), ("↓", 125), ("⇞", 116), ("C", 8)] {
            view.press(label, keyCode: code, rightHand: false, at: start + 251, physical: true, typingStroke: false)
            precondition(view.perched)
        }
        current = first([otherApp, second, tab])
        tick(251.1)
        let before = probes
        for i in 0..<20 { placement.scroll(down: 10, at: start + 252 + Double(i)/200) }
        precondition(before == probes)
        tick(252.11)
        precondition(view.perched && probes == before + 1)

        func type(_ t: Double) {
            view.press("A", keyCode: 0, rightHand: false, at: start + t, physical: true, typingStroke: true)
            precondition(!view.perched && panel.frame.origin == home)
        }
        type(253)
        placement.scroll(down: 24, at: start + 253.1)
        tick(253.15)
        tick(254.4)
        precondition(!view.perched)
        tick(254.51)
        precondition(view.perched)
        type(255)
        view.noteTyping(at: start + 256.1) // Auto-repeat while holding delete.
        tick(257.2)
        precondition(!view.perched)
        current = page
        tick(257.7)
        precondition(view.perched)
        type(258)
        placement.scroll(down: 24, at: start + 258.1)
        type(258.12)
        current = nil
        tick(258.15)
        tick(260)
        precondition(!view.perched && !view.isBusyForTravel(at: start + 260))

        // A page may open during a desk story. It takes priority over
        // automatic stories, but an explicit request can still play out.
        view.playVignette(.box, at: start + 261, automatic: true)
        current = page
        tick(261.1)
        precondition(!view.isPlayingInBox && view.perched)
        view.playVignette(.box, at: start + 262)
        tick(262.1)
        precondition(view.isPlayingInBox && !view.perched)
        view.clearKeyFeedback()
        tick(263)
        precondition(view.perched)
        tick(265, allowed: false)
        precondition(!view.perched)
        tick(266)
        precondition(view.perched)
        current = nil
        tick(266.3)
        precondition(!view.perched)
        current = page
        view.preview(.petting, at: start + 266.4)
        tick(266.85)
        tick(266.9)
        precondition(!view.perched)
        view.clearKeyFeedback()
        current = nil
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Away from browsers, the wheel still lifts a keycap.
            cursor = CGPoint(x: screen.minX + 10, y: screen.minY + 10)
            placement.scroll(down: 36, at: start + 267)
            tick(267.02)
            precondition(!view.perched && view.isBusyForTravel(at: start + 267.02))
            view.clearKeyFeedback()
        }
        placement.toggleReading()
        current = page
        tick(270)
        precondition(!view.perched)
        placement.readNow()
        tick(270.1)
        precondition(view.perched)
        current = nil
        tick(270.4)
        precondition(!view.perched)
        placement.readNow()
        tick(271)
        current = page
        tick(285)
        precondition(!view.perched)
        print("Browser selection, persistent reading, navigation, typing, repeats, scrolling, secure input and manual invitation passed.")
    }
}
