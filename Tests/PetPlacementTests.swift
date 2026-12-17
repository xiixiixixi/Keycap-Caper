import AppKit

// Run in a graphical session. Link Art/Plush beside the test executable.
// Never order the panel onscreen or post any events to the system.
@main
struct PetPlacementTests {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main?.visibleFrame else { fatalError("Expected a display") }
        let suite = "org.keycapcaper.placement-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "rascalFollowsBrowser")
        let rect = CGRect(origin: .zero, size: CatArt.size)
        let panel = NSPanel(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        let view = PetView(frame: rect)
        panel.contentView = view
        view.character = .rascal
        let placement = PetPlacement(panel: panel, view: view, defaults: defaults,
                                     frontBrowser: { nil }, pointer: { CGPoint(x: -99990, y: -99990) })
        view.onReturnToDesk = { [weak placement] in placement?.returnToDesk() }
        view.onDragStart = { [weak placement] in placement?.dragStarted() }
        view.onDragEnd = { [weak placement] in placement?.dragEnded() }

        var failures = 0
        func check(_ ok: Bool, _ message: String) {
            if !ok { failures += 1; print("FAIL", message) }
        }
        func checkDesk(_ origin: CGPoint, _ reason: String) {
            check(view.walkPhase == nil && !view.perched && panel.frame.origin == origin,
                  "\(reason) expected \(origin), got \(panel.frame.origin)")
            check(defaults.string(forKey: "petOrigin").map(NSPointFromString) == origin,
                  "\(reason) changed the saved position")
        }
        let duration = PlushMotion.walkDuration
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
        func completeWalk(from home: CGPoint, automatic: Bool = false) {
            let start = now + (automatic ? 300 : 0)
            if automatic { placement.tick(at: start, allowTravel: true) }
            else { placement.walkNow() }
            placement.tick(at: start + duration * 0.7, allowTravel: true)
            check(view.walkPhase != nil && panel.frame.origin != home, "Walk never left the desk")
            // The desk must already be back at its original coordinates in
            // the last animated frame, before the wide panel is reset.
            placement.tick(at: start + duration - 0.01, allowTravel: true)
            for x: CGFloat in [106, 241] {
                let key = CGPoint(x: home.x + x, y: home.y + 37)
                check(view.isPetPoint(panel.convertPoint(fromScreen: key)), "Keyboard shifted before landing")
            }
            placement.tick(at: start + duration + 0.1, allowTravel: true)
            checkDesk(home, automatic ? "Automatic walk" : "Manual walk")
        }

        let body = PetShelf.rascalDeskBody
        for x in [screen.minX - body.minX, screen.midX - body.midX, screen.maxX - body.maxX] {
            let home = CGPoint(x: x.rounded(), y: (screen.midY - rect.midY).rounded())
            defaults.set(NSStringFromPoint(home), forKey: "petOrigin")
            placement.restore()
            if reduced {
                placement.walkNow()
                checkDesk(home, "Reduced motion")
                continue
            }
            for _ in 0..<3 { completeWalk(from: home) }
            completeWalk(from: home, automatic: true)
            func interrupt(_ reason: String, _ action: () -> Void) {
                placement.walkNow()
                placement.tick(at: now + duration * 0.7, allowTravel: true)
                check(view.walkPhase != nil, "\(reason) expected an active walk")
                action()
                checkDesk(home, reason)
                view.clearKeyFeedback()
            }
            interrupt("Return") { placement.returnToDesk() }
            interrupt("Typing") { view.press("A", keyCode: 0, rightHand: false, at: now, physical: true, typingStroke: true) }
            interrupt("Scroll") { view.scroll(down: 60, at: now) }
            interrupt("Menu") { placement.trackingMenu = true; placement.trackingMenu = false }
            interrupt("Pause") { placement.tick(at: now, allowTravel: false) }

            // The first drag must start at the visible cat, even on the way back.
            for fraction in [0.2, 0.7, 0.9, 0.98] {
                placement.walkNow()
                placement.tick(at: now + duration * fraction, allowTravel: true)
                guard let phase = view.walkPhase else { check(false, "Missing drag pose"); continue }
                let sign: CGFloat = phase.sign == .minus ? -1 : 1
                let dx = sign * PlushMotion.halfStride * (2 * PlushMotion.travel(phase) - 1)
                let start = CGPoint(x: (panel.frame.minX + dx).rounded(), y: panel.frame.minY)
                let cursor = CGPoint(x: start.x + rect.midX, y: start.y + 94)
                func event(_ type: NSEvent.EventType, _ distance: CGFloat) -> NSEvent {
                    let screenPoint = CGPoint(x: cursor.x + sign * distance, y: cursor.y + distance)
                    return NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: screenPoint),
                                              modifierFlags: [], timestamp: now, windowNumber: panel.windowNumber,
                                              context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                }
                view.mouseDown(with: event(.leftMouseDown, 0))
                check(view.isTrackingPetPointer, "Expected visible fur under cursor at \(phase)")
                for distance: CGFloat in [6, 15, 8] {
                    view.mouseDragged(with: event(.leftMouseDragged, distance))
                    let target = CGPoint(x: start.x + sign * distance, y: start.y + distance)
                    check(panel.frame.origin == target && view.walkPhase == nil, "Drag jumped at \(phase)")
                }
                view.mouseUp(with: event(.leftMouseUp, 8))
                let moved = CGPoint(x: start.x + sign * 8, y: start.y + 8)
                checkDesk(moved, "Drag ended")
                completeWalk(from: moved)
                placement.restore()
                checkDesk(moved, "Restored after drag")
            }
        }
        check(!panel.isVisible, "The test panel must remain hidden")
        defaults.removePersistentDomain(forName: suite)
        guard failures == 0 else { print("\(failures) placement failures"); exit(1) }
        print(reduced ? "Reduced motion passed, animated tests skipped." :
              "Walk, interruption, drag and desk restoration passed.")
    }
}
