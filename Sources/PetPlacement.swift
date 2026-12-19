import AppKit

/// The shelf for the cat's paws is in the pet's own coordinate system.
enum PetShelf {
    static let deskBody = CGRect(x: 62, y: 15, width: 201, height: 223)
    // Include the open box on the desk and the tail hanging below the window.
    static let rascalDeskBody = CGRect(x: 47, y: 12, width: 226, height: 215)
    static let walkingBody = rascalDeskBody.insetBy(dx: -PlushMotion.halfStride, dy: 0)
    static let denBody = rascalDeskBody
    static let readingBody = CGRect(x: 64, y: 5, width: 212, height: 188)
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
        readingOrigin(window: window, screens: screens, corner: nil)
    }
}

struct BrowserWindow {
    let id: CGWindowID
    let frame: CGRect
    var acceptsPageTurn = true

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

    static func visible() -> BrowserWindow? {
        // Switching apps doesn't remove the browser from this desktop.
        // Window order still puts the most recently used browser first.
        let owners = Set(NSWorkspace.shared.runningApplications.compactMap { app -> pid_t? in
            guard let id = app.bundleIdentifier?.lowercased(),
                  browsers.contains(id) || id == defaultBrowser else { return nil }
            return app.processIdentifier
        })
        guard !owners.isEmpty, let main = NSScreen.screens.first,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        return firstVisible(in: rows, owners: owners, top: main.frame.maxY,
                            screens: NSScreen.screens.map(\.visibleFrame), pointer: NSEvent.mouseLocation)
    }

    static func firstVisible(in rows: [[String: Any]], owners: Set<pid_t>, top: CGFloat,
                             screens: [CGRect], pointer: CGPoint) -> BrowserWindow? {
        // Just geometry, ownership and stacking, with no screen capture or AX access.
        var covered = false
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = row[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"],
                  w > 0, h > 0 else { continue }
            let frame = CGRect(x: x, y: top - y - h, width: w, height: h)
            // Still accompany a background browser, but a wheel gesture over
            // another window must not pull the cat away from the keyboard early.
            let hit = frame.contains(pointer)
            guard w >= 220, h >= 140,
                  let owner = row[kCGWindowOwnerPID as String] as? pid_t, owners.contains(owner),
                  let number = row[kCGWindowNumber as String] as? CGWindowID,
                  PetShelf.readingOrigin(window: frame, screens: screens) != nil else {
                covered = covered || hit
                continue
            }
            return BrowserWindow(id: number, frame: frame, acceptsPageTurn: hit && !covered)
        }
        return nil
    }
}

/// Temporary reading positions are independent of the desk spot the person chose.
final class PetPlacement {
    private let panel: NSPanel
    private let view: PetView
    private let defaults: UserDefaults
    private let frontBrowser: () -> BrowserWindow?
    private let pointer: () -> CGPoint
    private let clock: () -> TimeInterval
    private let originKey = "petOrigin"
    private let readingKey = "rascalFollowsBrowser"
    private let walksKey = "rascalWalks"
    private var deskBeforeReading: CGPoint?
    private var deskBeforeBox: CGPoint?
    private var readingSpot: CGPoint?
    private var readingWindow: BrowserWindow?
    // Temporary choices follow window IDs, never a page URL or a saved desk position.
    private enum WindowChoice { case corner(ReadingCorner), desk }
    private var choices: [CGWindowID: WindowChoice] = [:]
    private var draggedFrom: (id: CGWindowID, desk: CGPoint)?
    private var nextBrowserProbe: TimeInterval = 0
    private var waitUntil: TimeInterval = 0
    private var invitationUntil: TimeInterval?
    private var lastScroll = -TimeInterval.infinity
    private var pageScroll: (down: CGFloat, time: TimeInterval)?
    private var nextWalk: TimeInterval = 0
    private struct Walk {
        let home: CGPoint
        let direction: CGFloat
        let born: TimeInterval
    }
    private var walk: Walk?
    private var dragging = false
    var trackingMenu = false { didSet { if trackingMenu { stopWalk() } } }

    var followsBrowser: Bool { defaults.bool(forKey: readingKey) }
    var walks: Bool { defaults.bool(forKey: walksKey) }
    private var screens: [CGRect] { NSScreen.screens.map(\.visibleFrame) }
    private var deskBody: CGRect { view.character == .rascal ? PetShelf.rascalDeskBody : PetShelf.deskBody }
    private var now: TimeInterval { clock() }

    init(panel: NSPanel, view: PetView, defaults: UserDefaults,
         frontBrowser: @escaping () -> BrowserWindow? = BrowserWindow.visible,
         pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.panel = panel
        self.view = view
        self.defaults = defaults
        self.frontBrowser = frontBrowser
        self.pointer = pointer
        self.clock = clock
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
        if let window = readingWindow { choices[window.id] = nil }
        leaveCurrentBrowser()
        defaults.removeObject(forKey: originKey)
        corner()
    }

    func toggleReading() {
        let enable = !followsBrowser
        defaults.set(enable, forKey: readingKey)
        if enable { readNow() }
        else {
            readingWindow = nil
            view.resetReadingPace()
            returnToDesk()
        }
    }

    func toggleWalks() {
        defaults.set(!walks, forKey: walksKey)
        stopWalk()
        scheduleWalk()
    }

    func readNow() {
        if view.isPlayingInBox { view.clearKeyFeedback() }
        restoreBoxDesk()
        waitUntil = 0
        nextBrowserProbe = 0
        // A menu invitation can precede a switch to the browser. Do not
        // disable walks indefinitely if there is no visible browser.
        invitationUntil = now + 10
        stopWalk()
    }

    private func stopWalk(forDrag: Bool = false) {
        if let walk {
            if forDrag, let phase = view.walkPhase {
                let dx = walk.direction * PlushMotion.halfStride * (2 * PlushMotion.travel(phase) - 1)
                moveDesk(to: CGPoint(x: panel.frame.minX + dx, y: walk.home.y))
            } else {
                moveDesk(to: walk.home)
            }
        }
        walk = nil
        if view.walkPhase != nil { view.walkPhase = nil }
    }

    private func leavePerch() {
        guard let desk = deskBeforeReading else { return }
        deskBeforeReading = nil
        view.perched = false
        moveDesk(to: desk)
        scheduleWalk()
    }

    func returnToDesk() {
        invitationUntil = nil
        resetBrowser()
        waitUntil = 0
        stopWalk()
        restoreBoxDesk()
        leavePerch()
        scheduleWalk()
    }

    func leaveCurrentBrowser() {
        returnToDesk()
        waitUntil = now + 12
    }

    func dragStarted() {
        deskBeforeBox = nil
        stopWalk(forDrag: true)
        dragging = true
        invitationUntil = nil
        if view.perched, let window = readingWindow, let desk = deskBeforeReading {
            draggedFrom = (window.id, desk)
        }
        resetBrowser()
        // Keep the compact pose under the hand until the drag finishes.
        deskBeforeReading = nil
    }

    func dragEnded() {
        dragging = false
        defer { draggedFrom = nil }
        if let source = draggedFrom, let window = frontBrowser(), window.id == source.id {
            // Bound session-only hints even if many different windows have been closed.
            if choices.count >= 64, choices[source.id] == nil, let old = choices.keys.first {
                choices.removeValue(forKey: old)
            }
            let areas = screens
            if let corner = PetShelf.droppedCorner(origin: panel.frame.origin, window: window.frame, screens: areas),
               let spot = PetShelf.readingOrigin(window: window.frame, screens: areas, corner: corner) {
                choices[source.id] = .corner(corner)
                deskBeforeReading = clampedDesk(source.desk)
                readingWindow = window
                readingSpot = spot
                view.perched = true
                place(at: spot)
                return
            }
            // A deliberate drop away from both corners puts the desk here.
            // Don't undo it ten seconds later in this same window.
            choices[source.id] = .desk
        }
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
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let body = PetShelf.walkingBody
        let start = clampedDesk(panel.frame.origin)
        guard let screen = PetShelf.area(for: body.offsetBy(dx: start.x, dy: start.y), in: screens) else { return }
        let left = start.x + body.minX - screen.minX, right = screen.maxX - start.x - body.maxX
        let direction: CGFloat = min(left, right) > 160 ? (Bool.random() ? 1 : -1) : (right > left ? 1 : -1)
        // The footage already includes the forward travel. Keep the panel still.
        let half = PlushMotion.halfStride * direction
        let middle = PetShelf.clamp(CGPoint(x: start.x + half, y: start.y), body: body, to: screen)
        place(at: middle)
        walk = Walk(home: start, direction: direction, born: time)
        view.walkPhase = direction < 0 ? -CGFloat.zero : .zero
    }

    private func resetBrowser() {
        readingSpot = nil
        pageScroll = nil
        lastScroll = -.infinity
        nextBrowserProbe = 0
    }

    private func probeBrowser(at time: TimeInterval) {
        let window = frontBrowser()
        if readingWindow?.id != window?.id { view.resetReadingPace(at: time) }
        readingWindow = window
        readingSpot = window.flatMap { page -> CGPoint? in
            if case .desk = choices[page.id] {
                guard invitationUntil != nil else { return nil }
                choices[page.id] = nil
            }
            if case .corner(let corner) = choices[page.id] {
                return PetShelf.readingOrigin(window: page.frame, screens: screens, corner: corner)
            }
            return PetShelf.readingOrigin(window: page.frame, screens: screens)
        }
        nextBrowserProbe = time + (readingSpot == nil ? 0.5 : 0.2)
    }

    // Don't start an automatic imitation halfway through the short pause
    // before perching. Explicitly requested performances are independent.
    func recordBeat(eligible: Bool, at time: TimeInterval) {
        view.recordBeat(eligible: eligible && readingSpot == nil && !view.perched, at: time)
    }

    // Give page turns priority over the wheel's desk trick.
    func scroll(down: CGFloat, at time: TimeInterval) {
        guard down.isFinite, abs(down) > 0.01, !trackingMenu, !dragging,
              !view.moving, !view.isTrackingPetPointer else { return }
        if view.character == .rascal, !view.perched, followsBrowser,
           walk == nil, time >= waitUntil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Keep window enumeration off the input callback. A new gesture
            // requests one fresh observation on the next animation tick.
            if time - lastScroll > 0.4 { nextBrowserProbe = 0 }
            lastScroll = time
            pageScroll = (down, time)
            return
        }
        view.scroll(down: down, at: time)
    }

    private func updateReading(at time: TimeInterval) {
        if let invitationUntil, time >= invitationUntil { self.invitationUntil = nil }
        let invited = invitationUntil != nil
        guard followsBrowser || invited || view.perched else { return }
        if time >= nextBrowserProbe { probeBrowser(at: time) }
        // Consume a queued wheel gesture only on this tick. A gesture during
        // typing must not start a theft and hold the cat at the keyboard.
        let scroll = pageScroll.flatMap { time - $0.time < 0.25 && view.lastTyping <= $0.time ? $0.down : nil }
        pageScroll = nil
        guard let spot = readingSpot else {
            if view.perched { leavePerch() }
            if let scroll { view.scroll(down: scroll, at: time) }
            return
        }
        if !view.perched {
            let pageTurn = scroll != nil && readingWindow?.acceptsPageTurn == true &&
                readingWindow?.frame.contains(pointer()) == true
            guard invited || (time >= waitUntil && view.readyToRead(at: time, pageTurn: pageTurn)) else { return }
            restoreBoxDesk()
            deskBeforeReading = panel.frame.origin
            view.perched = true
            nextBrowserProbe = time + 0.2
        }
        invitationUntil = nil
        place(at: spot)
        if let scroll { view.scroll(down: scroll, at: time) }
    }

    func tick(at time: TimeInterval, allowTravel: Bool) {
        // Give the cat room to enter the box from the side on a narrow edge,
        // then return its desk to the exact spot the user chose.
        if !dragging, view.isPlayingInBox, deskBeforeBox == nil {
            let original = panel.frame.origin
            deskBeforeBox = original
            place(at: clampedDesk(original, fitting: PetShelf.denBody))
        } else if !view.isPlayingInBox { restoreBoxDesk() }
        let pointer = self.pointer()
        let overPet = panel.frame.contains(pointer) && view.isPetPoint(view.convert(panel.convertPoint(fromScreen: pointer), from: nil))
        let takesMouse = view.moving || view.isTrackingPetPointer || overPet || dragging || trackingMenu
        if panel.ignoresMouseEvents == takesMouse { panel.ignoresMouseEvents = !takesMouse }
        guard !dragging, !view.isTrackingPetPointer, !trackingMenu, !view.moving else { return }
        guard view.character == .rascal, allowTravel else {
            if walk != nil || view.perched || readingSpot != nil || invitationUntil != nil || pageScroll != nil {
                returnToDesk()
            }
            return
        }
        if let walk {
            if followsBrowser && time >= waitUntil && time >= nextBrowserProbe { probeBrowser(at: time) }
            if view.isBusyForTravel(at: time) || (readingSpot != nil && time >= waitUntil) {
                stopWalk()
                return
            }
            let t = min(1, max(0, (time - walk.born) / PlushMotion.walkDuration))
            view.walkPhase = walk.direction * t
            if t >= 1 { stopWalk() }
            return
        }
        updateReading(at: time)
        if walks && !view.perched && readingSpot == nil && invitationUntil == nil && time >= nextWalk && !overPet &&
            !view.isBusyForTravel(at: time) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            startWalk(at: time)
        }
    }
}
