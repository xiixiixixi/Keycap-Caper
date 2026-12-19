import AppKit

// Exercise the overlay in an invisible panel, on a synthetic clock and window.
@main
struct ReadingExperienceTests {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let screen = NSScreen.main!.visibleFrame
        let original = CGPoint(x: (screen.midX - 160).rounded(), y: screen.minY + 30)
        let suite = "org.keycapcaper.experience-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(NSStringFromPoint(original), forKey: "petOrigin")
        defaults.set(false, forKey: "rascalWalks")
        let panel = NSPanel(contentRect: .init(origin: original, size: CatArt.size),
                            styleMask: .borderless, backing: .buffered, defer: false)
        let view = PetView(frame: CGRect(origin: .zero, size: CatArt.size))
        view.character = .rascal
        panel.contentView = view
        let window = BrowserWindow(id: 10, frame: screen)
        var page: BrowserWindow? = window
        var cursor = CGPoint(x: screen.midX, y: screen.midY)
        var time = ProcessInfo.processInfo.systemUptime
        let placement = PetPlacement(panel: panel, view: view, defaults: defaults,
                                     frontBrowser: { page }, pointer: { cursor }, clock: { time })
        view.onReturnToDesk = { [weak placement] in placement?.returnToDesk() }
        view.onDragStart = { [weak placement] in placement?.dragStarted() }
        view.onDragEnd = { [weak placement] in placement?.dragEnded() }
        placement.restore()
        func tick(_ delay: Double) {
            time += delay
            placement.tick(at: time, allowTravel: true)
            precondition(!panel.isVisible)
        }
        func type(_ count: Int) {
            for i in 0..<count {
                time += 0.1
                let right = i % 2 == 1
                view.press(right ? "J" : "F", keyCode: right ? 38 : 3, rightHand: right, at: time,
                           physical: true, typingStroke: true)
                tick(0)
                precondition(!view.perched)
            }
        }
        func drag(to target: CGPoint) {
            let start = panel.frame.origin
            func event(_ type: NSEvent.EventType, _ origin: CGPoint) -> NSEvent {
                cursor = CGPoint(x: origin.x + 160, y: origin.y + 100)
                return NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: cursor),
                                          modifierFlags: [], timestamp: time, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            view.mouseDown(with: event(.leftMouseDown, start))
            precondition(view.isTrackingPetPointer)
            view.mouseDragged(with: event(.leftMouseDragged, target))
            view.mouseUp(with: event(.leftMouseUp, target))
            cursor = CGPoint(x: screen.midX, y: screen.midY)
        }

        tick(0)
        let right = panel.frame.origin
        precondition(view.perched)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            type(12)
            tick(2.2)
            precondition(!view.perched, "Pause to think")
            type(12)
            tick(3.15)
            precondition(!view.perched)
            tick(0.10)
            precondition(view.perched)
            type(12)
            tick(0.5)
            placement.scroll(down: 15, at: time)
            tick(0.02)
            precondition(view.perched, "Deliberate page turn")
        }
        type(1)
        tick(1.4)
        precondition(!view.perched)
        tick(0.15)
        precondition(view.perched)

        let left = CGPoint(x: screen.minX + 16 - PetShelf.readingBody.minX, y: right.y)
        drag(to: left)
        tick(11)
        precondition(view.perched && panel.frame.origin == left, "Keep selected window corner")
        precondition(defaults.string(forKey: "petOrigin").map(NSPointFromString) == original)
        type(1)
        precondition(panel.frame.origin == original)
        tick(1.6)
        precondition(view.perched && panel.frame.origin == left)
        view.noteTyping(at: time, demo: true)
        placement.scroll(down: 10, at: time + 0.01)
        tick(0.03)
        precondition(!view.perched, "Keep the first demo tap at the desk")
        tick(1.6)
        precondition(view.perched && panel.frame.origin == left)
        page = BrowserWindow(id: 11, frame: screen)
        tick(0.3)
        precondition(panel.frame.origin == right)
        page = window
        tick(0.3)
        precondition(panel.frame.origin == left)
        page = BrowserWindow(id: 10, frame: screen.insetBy(dx: 15, dy: 15))
        tick(0.3)
        precondition(panel.frame.origin.x == left.x + 15)
        page = nil
        tick(0.3)
        precondition(!view.perched && panel.frame.origin == original)

        page = BrowserWindow(id: 12, frame: screen)
        tick(0.55)
        precondition(view.perched && panel.frame.origin == right)
        let newDesk = CGPoint(x: original.x, y: (screen.midY - 100).rounded())
        drag(to: newDesk)
        tick(15)
        precondition(!view.perched && panel.frame.origin == newDesk)
        precondition(defaults.string(forKey: "petOrigin").map(NSPointFromString) == newDesk)
        placement.readNow()
        tick(0.1)
        precondition(view.perched)
        page = nil
        tick(0.3)
        precondition(!view.perched && panel.frame.origin == newDesk)
        print("Typing pauses, prompt scrolling, window corners, off-window drags and desk restoration passed.")
    }
}
