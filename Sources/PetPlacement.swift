import AppKit

/// The shelf for the cat's paws is in the pet's own coordinate system.
enum PetShelf {
    static let deskBody = CGRect(x: 62, y: 15, width: 201, height: 223)
    // Include the open box on the desk and the tail hanging below the window.
    static let rascalDeskBody = CGRect(x: 72, y: 15, width: 204, height: 218)
    static let walkingBody = CGRect(x: 13, y: 10, width: 292, height: 225)
    static let denBody = CGRect(x: 10, y: 3, width: 305, height: 239)
    static let readingBody = CGRect(x: 77, y: 11, width: 195, height: 215)
    static let pawLine: CGFloat = 60

    static func area(for rect: CGRect, in screens: [CGRect]) -> CGRect? {
        guard !screens.isEmpty else { return nil }
        func overlap(_ screen: CGRect) -> CGFloat {
            let shared = screen.intersection(rect)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        // For an unplugged display use the closest remaining visible screen.
        func distance(_ screen: CGRect) -> CGFloat {
            hypot(max(0, max(screen.minX - rect.midX, rect.midX - screen.maxX)),
                  max(0, max(screen.minY - rect.midY, rect.midY - screen.maxY)))
        }
        return screens.max {
            let a = overlap($0), b = overlap($1)
            return a == b ? distance($0) > distance($1) : a < b
        }
    }

    static func clamp(_ origin: CGPoint, body: CGRect, to screen: CGRect) -> CGPoint {
        CGPoint(x: min(max(origin.x, screen.minX - body.minX), screen.maxX - body.maxX).rounded(),
                y: min(max(origin.y, screen.minY - body.minY), screen.maxY - body.maxY).rounded())
    }

    static func readingOrigin(window: CGRect, screens: [CGRect]) -> CGPoint? {
        guard let screen = area(for: window, in: screens) else { return nil }
        let shown = screen.intersection(window)
        guard !shown.isNull, shown.width >= 180, shown.height >= 100 else { return nil }
        let body = readingBody
        let feetAtTop = window.maxY - pawLine
        let rightCorner = shown.maxX - 16 - body.maxX
        let origin: CGPoint
        if feetAtTop + body.maxY <= screen.maxY {
            origin = CGPoint(x: rightCorner, y: feetAtTop)
        } else if window.maxX + body.width - 7 < screen.maxX {
            origin = CGPoint(x: window.maxX - body.minX - 7, y: shown.minY + 24 - pawLine)
        } else if window.minX - body.width + 7 > screen.minX {
            origin = CGPoint(x: window.minX - body.maxX + 7, y: shown.minY + 24 - pawLine)
        } else {
            // A maximized browser leaves no space outside the frame. Settle
            // against its bottom edge, away from the tab and address bars.
            origin = CGPoint(x: rightCorner, y: shown.minY + 10 - pawLine)
        }
        return clamp(origin, body: body, to: screen)
    }
}

private struct BrowserWindow {
    let id: CGWindowID
    let frame: CGRect

    private static let browsers: Set<String> = [
        "com.apple.safari", "com.apple.safaritechnologypreview", "com.google.chrome",
        "com.google.chrome.canary", "com.google.chrome.beta", "com.google.chrome.dev",
        "org.chromium.chromium", "com.microsoft.edgemac", "com.microsoft.edgemac.beta",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "com.brave.browser", "com.vivaldi.vivaldi", "company.thebrowser.browser",
        "company.thebrowser.dia", "com.kagi.kagimacos", "app.zen-browser.zen",
        "com.duckduckgo.macos.browser", "com.operasoftware.opera"
    ]
    private static let defaultBrowser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.invalid")!)
        .flatMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() }

    static func frontmost() -> BrowserWindow? {
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier?.lowercased(),
              browsers.contains(id) || id == defaultBrowser, let main = NSScreen.screens.first,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        // Just geometry, ownership and stacking, with no screen capture or AX access.
        for row in rows where row[kCGWindowOwnerPID as String] as? pid_t == front.processIdentifier {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let number = row[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = row[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"],
                  w >= 220, h >= 140 else { continue }
            return BrowserWindow(id: number, frame: CGRect(x: x, y: main.frame.maxY - y - h, width: w, height: h))
        }
        return nil
    }
}

/// Temporary reading positions are independent of the desk spot the person chose.
final class PetPlacement {
    private let panel: NSPanel
    private let view: PetView
    private let defaults: UserDefaults
    private let originKey = "petOrigin"
    private let readingKey = "rascalFollowsBrowser"
    private let walksKey = "rascalWalks"
    private var deskBeforeReading: CGPoint?
    private var deskBeforeBox: CGPoint?
    private var browserID: CGWindowID?
    private var manuallyLeftWindow: CGWindowID?
    private var browserSince: TimeInterval = 0
    private var nextBrowserProbe: TimeInterval = 0
    private var waitUntil: TimeInterval = 0
    private var requestedPerch = false
    private var visitEnds: TimeInterval?
    private var nextWalk: TimeInterval = 0
    private struct Walk {
        let start: CGPoint
        let finish: CGPoint
        let born: TimeInterval
        let duration: TimeInterval
    }
    private var walk: Walk?
    private var dragging = false
    var trackingMenu = false { didSet { if trackingMenu { stopWalk() } } }

    var followsBrowser: Bool { defaults.bool(forKey: readingKey) }
    var walks: Bool { defaults.bool(forKey: walksKey) }
    private var screens: [CGRect] { NSScreen.screens.map(\.visibleFrame) }
    private var deskBody: CGRect { view.character == .rascal ? PetShelf.rascalDeskBody : PetShelf.deskBody }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(panel: NSPanel, view: PetView, defaults: UserDefaults) {
        self.panel = panel
        self.view = view
        self.defaults = defaults
        defaults.register(defaults: [readingKey: true, walksKey: true])
    }

    func restore() {
        if let saved = defaults.string(forKey: originKey) {
            moveDesk(to: NSPointFromString(saved))
        } else { corner() }
        scheduleWalk()
    }

    private func corner() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let rect = screen.visibleFrame
        moveDesk(to: CGPoint(x: rect.maxX - panel.frame.width - 12, y: rect.minY + 12))
    }

    func resetToCorner() {
        deskBeforeBox = nil
        leaveCurrentBrowser()
        defaults.removeObject(forKey: originKey)
        corner()
    }

    func toggleReading() {
        let enable = !followsBrowser
        defaults.set(enable, forKey: readingKey)
        if enable { readNow() }
        else { requestedPerch = false; returnToDesk() }
    }

    func toggleWalks() {
        defaults.set(!walks, forKey: walksKey)
        stopWalk()
        scheduleWalk()
    }

    func readNow() {
        if view.isPlayingInBox { view.clearKeyFeedback() }
        restoreBoxDesk()
        manuallyLeftWindow = nil
        waitUntil = 0
        nextBrowserProbe = 0
        requestedPerch = true
        visitEnds = nil
        stopWalk()
    }

    private func stopWalk() {
        walk = nil
        if view.walkPhase != nil { view.walkPhase = nil }
    }

    private func leavePerch() {
        guard let desk = deskBeforeReading else { return }
        deskBeforeReading = nil
        visitEnds = nil
        view.perched = false
        moveDesk(to: desk)
    }

    func returnToDesk() {
        requestedPerch = false
        waitUntil = now + 10
        stopWalk()
        restoreBoxDesk()
        leavePerch()
        scheduleWalk()
    }

    func leaveCurrentBrowser() {
        manuallyLeftWindow = browserID
        returnToDesk()
    }

    func dragStarted() {
        dragging = true
        deskBeforeBox = nil
        stopWalk()
        requestedPerch = false
        // Keep the compact pose under the hand until the drag finishes.
        manuallyLeftWindow = browserID
        visitEnds = nil
        deskBeforeReading = nil
    }

    func dragEnded() {
        dragging = false
        view.perched = false
        moveDesk(to: panel.frame.origin)
        defaults.set(NSStringFromPoint(panel.frame.origin), forKey: originKey)
        waitUntil = now + 10
        scheduleWalk()
    }

    func screenChanged() {
        stopWalk()
        if let old = deskBeforeBox {
            let desk = clampedDesk(old)
            deskBeforeBox = desk
            place(at: clampedDesk(desk, fitting: PetShelf.denBody))
        } else if let old = deskBeforeReading { deskBeforeReading = clampedDesk(old) }
        else { moveDesk(to: panel.frame.origin) }
        nextBrowserProbe = 0
    }

    private func clampedDesk(_ origin: CGPoint, fitting body: CGRect? = nil) -> CGPoint {
        let body = body ?? deskBody
        guard let area = PetShelf.area(for: body.offsetBy(dx: origin.x, dy: origin.y), in: screens) else { return origin }
        return PetShelf.clamp(origin, body: body, to: area)
    }

    private func moveDesk(to origin: CGPoint) { place(at: clampedDesk(origin)) }

    private func restoreBoxDesk() {
        guard let original = deskBeforeBox else { return }
        deskBeforeBox = nil
        moveDesk(to: original)
    }

    private func place(at origin: CGPoint) {
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    private func scheduleWalk() { nextWalk = now + .random(in: 55...105) }

    func walkNow() {
        leaveCurrentBrowser()
        startWalk(at: now)
    }

    private func startWalk(at time: TimeInterval) {
        scheduleWalk()
        let body = PetShelf.walkingBody
        let start = clampedDesk(panel.frame.origin, fitting: body)
        guard let screen = PetShelf.area(for: body.offsetBy(dx: start.x, dy: start.y), in: screens) else { return }
        let left = start.x + body.minX - screen.minX, right = screen.maxX - start.x - body.maxX
        let direction: CGFloat = min(left, right) > 160 ? (Bool.random() ? 1 : -1) : (right > left ? 1 : -1)
        let target = PetShelf.clamp(CGPoint(x: start.x + direction * .random(in: 82...154),
                                             y: start.y + .random(in: -34...34)), body: body, to: screen)
        let distance = hypot(target.x - start.x, target.y - start.y)
        guard distance > 12 else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { place(at: target); return }
        walk = Walk(start: start, finish: target, born: time, duration: Double(distance) / 58)
        view.walkPhase = target.x < start.x ? -CGFloat.zero : .zero
    }

    func tick(at time: TimeInterval, allowTravel: Bool) {
        // Give the cat room to enter the box from the side on a narrow edge,
        // then return its desk to the exact spot the user chose.
        if !dragging, view.isPlayingInBox, deskBeforeBox == nil {
            let original = panel.frame.origin
            deskBeforeBox = original
            place(at: clampedDesk(original, fitting: PetShelf.denBody))
        } else if !view.isPlayingInBox { restoreBoxDesk() }
        let pointer = NSEvent.mouseLocation
        let overPet = panel.frame.contains(pointer) && view.isPetPoint(view.convert(panel.convertPoint(fromScreen: pointer), from: nil))
        let takesMouse = view.moving || view.isTrackingPetPointer || overPet || dragging || trackingMenu
        if panel.ignoresMouseEvents == takesMouse { panel.ignoresMouseEvents = !takesMouse }
        guard !dragging, !view.isTrackingPetPointer, !trackingMenu, !view.moving else { return }
        guard view.character == .rascal, allowTravel else {
            if walk != nil || view.perched { returnToDesk() }
            return
        }
        if let walk {
            if view.isBusyForTravel(at: time) {
                stopWalk()
                return
            }
            let t = min(1, max(0, (time - walk.born) / walk.duration))
            let ease = t * t * (3 - 2 * t)
            place(at: CGPoint(x: (walk.start.x + (walk.finish.x - walk.start.x) * ease).rounded(),
                              y: (walk.start.y + (walk.finish.y - walk.start.y) * ease).rounded()))
            let cadence = CGFloat(ease * walk.duration * 2.7 * 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
            view.walkPhase = walk.finish.x < walk.start.x ? -cadence : cadence
            if t >= 1 { stopWalk() }
            return
        }
        if let visitEnds, time >= visitEnds && !overPet {
            leavePerch()
            waitUntil = time + .random(in: 75...125)
        }
        if (followsBrowser || requestedPerch || view.perched) && time >= nextBrowserProbe {
            nextBrowserProbe = time + (view.perched ? 0.24 : 0.75)
            let current = BrowserWindow.frontmost()
            if browserID != current?.id {
                manuallyLeftWindow = nil
                browserID = current?.id
                browserSince = time
            }
            if let current, current.id != manuallyLeftWindow,
               let spot = PetShelf.readingOrigin(window: current.frame, screens: screens) {
                let ready = time >= waitUntil && time - browserSince >= 9 &&
                    !overPet && !view.isBusyForTravel(at: time)
                if view.perched || requestedPerch || ready {
                    if !view.perched {
                        deskBeforeReading = panel.frame.origin
                        // An invited reader stays. A spontaneous visit ends after a short read.
                        visitEnds = requestedPerch ? nil : time + .random(in: 42...74)
                        view.perched = true
                    }
                    requestedPerch = false
                    place(at: spot)
                }
            } else if view.perched { leavePerch() }
        }
        if walks && !view.perched && !requestedPerch && time >= nextWalk && !overPet &&
            !view.isBusyForTravel(at: time) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            startWalk(at: time)
        }
    }
}
