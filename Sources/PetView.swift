import AppKit

enum PetPlay: String, CaseIterable {
    case theft, rascalTheft, echo, fishing, stash, yarn, petting, bubble, mahjong

    var title: String {
        switch self {
        case .theft: return "小浣熊偷键帽"
        case .rascalTheft: return "小坏蛋偷大键帽"
        case .echo: return "学我的节奏"
        case .fishing: return "水獭滚轮钓鱼"
        case .stash: return "小坏蛋滚轮抠键帽"
        case .yarn: return "小黑猫滚毛线团"
        case .petting: return "摸摸搭档的头"
        case .bubble: return "接住按键气泡"
        case .mahjong: return "麻将轴自摸"
        }
    }
}

final class PetView: NSView {
    private struct Bubble {
        let label: String
        let lane: Int
        let born: TimeInterval
    }

    private var bubbles: [Bubble] = []
    private var nextLane = 0
    private let deskScene = DeskScene()
    private let affection = PetAffection()
    private var echo = RhythmEcho()
    private var tempo = TypingTempo()
    private var plush = PlushMotion()
    private var deskPlate = PlushPlate(.desk, 22)
    private var perchedSince: TimeInterval = 0
    private var sampledTempo = TypingTempo.Pose()
    private var previewActor: PetCharacter?
    private var actor: PetCharacter { previewActor ?? character }
    var onEchoTap: ((String, Int, Float) -> Void)?
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onReturnToDesk: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    private var pointerStart: (mouse: CGPoint, origin: CGPoint)?
    private var draggingPet = false
    var isTrackingPetPointer: Bool { pointerStart != nil }
    private var hitMask: PetHitMask?
    private let pixelProbe = PetPixelProbe()
    private var artworkScale: CGFloat = 1
    private var vignette: RascalVignette?
    private var automaticStory = false
    var isPlayingInBox: Bool { vignette?.kind == .box }
    private var decks: [RascalVignette.Trigger: [RascalVignette.Kind]] = [:]
    private var lastStory: RascalVignette.Kind?
    private static let deskQuiet: TimeInterval = 10
    private var windowPace = WindowStoryPace()
    private var nextStory = ProcessInfo.processInfo.systemUptime + PetView.deskQuiet
    private var pageTurn: CGFloat = 0
    private var lastPageTurn = -TimeInterval.infinity
    private var swipeStart = -TimeInterval.infinity
    private var pendingSwipe: CGFloat?
    private var lastClickPlay = -TimeInterval.infinity
    var perched = false {
        didSet {
            guard oldValue != perched else { return }
            clearKeyFeedback()
            perchedSince = ProcessInfo.processInfo.systemUptime
            lastPageTurn = -.infinity
        }
    }
    func resetReadingPace(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        windowPace = WindowStoryPace()
        if perched { nextStory = windowPace.onArrival(at: now) }
    }
    var walkPhase: CGFloat? {
        didSet {
            if walkPhase != oldValue { needsDisplay = true }
            if walkPhase == nil && oldValue != nil {
                nextStory = max(nextStory, ProcessInfo.processInfo.systemUptime + 4)
            }
        }
    }
    private var lastTick: TimeInterval?
    private var slipLookUntil: TimeInterval = 0
    private var slipGaze = CGVector.zero
    private var lastLeftPress = -TimeInterval.infinity
    private var lastRightPress = -TimeInterval.infinity
    private var lastKeyPress = -TimeInterval.infinity
    private(set) var lastTyping = -TimeInterval.infinity
    private enum TypingPause { case ordinary, burst, demo }
    private var typingPause: TypingPause = .ordinary
    private var keyIndex: Int?
    private var leftKey: Int?
    private var rightKey: Int?
    private var leftSpeed: CGFloat = 0
    private var rightSpeed: CGFloat = 0
    private var leftStart = CGPoint(x: 133, y: 51)
    private var rightStart = CGPoint(x: 182, y: 51)
    private var lastBreathSample = -TimeInterval.infinity
    private var breath: CGFloat = 0
    private var reducedMotion = false
    private var gaze = CGVector.zero
    private var nextBlink = ProcessInfo.processInfo.systemUptime + 3
    private var blink: CGFloat = 0
    private var activePress = false
    private var combo: (trick: ComboTrick, born: TimeInterval, reducedMotion: Bool)?
    private var cursorSample: (location: NSPoint, time: TimeInterval)?
    private var lastMouseMovement = -TimeInterval.infinity
    private var mouseReach: CGFloat = 0
    private var mouseOffset = CGVector.zero
    private var mouseTarget = CGVector.zero
    private var mousePress: CGFloat = 0
    private var wheel = MouseWheelMotion()

    var character: PetCharacter = .cat {
        didSet {
            resetPlay()
            setAccessibilityLabel("桌宠搭档，\(character.menuTitle)")
            needsDisplay = true
        }
    }

    var moving = false {
        didSet {
            if moving { resetPlay() }
            needsDisplay = true
        }
    }

    var showsBubbles = true {
        didSet {
            if !showsBubbles { clearBubbles() }
        }
    }

    var showsCombos = true {
        didSet {
            if !showsCombos { combo = nil; needsDisplay = true }
        }
    }

    func showCombo(_ trick: ComboTrick, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard showsCombos else { return }
        resetPlay()
        clearBubbles()
        combo = (trick, now, NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        needsDisplay = true
    }

    func noteTyping(at now: TimeInterval, demo: Bool = false) {
        if perched || walkPhase != nil { onReturnToDesk?() }
        lastTyping = now
        typingPause = demo ? .demo : .ordinary
    }

    func press(_ label: String, keyCode: Int?, rightHand: Bool, at now: TimeInterval,
               physical: Bool = false, mahjong: Bool = false, typingStroke: Bool = false) {
        let code = keyCode ?? PetKeyboard.code(forDemoLabel: label)
        // Navigation, modifiers and shortcuts keep their labels and sounds,
        // but they don't pull a reading cat back to the keyboard.
        if physical && perched && !typingStroke {
            if showsBubbles { showBubble(label, at: now) }
            return
        }
        if physical {
            if typingStroke { noteTyping(at: now) }
            else if walkPhase != nil { onReturnToDesk?() }
            vignette = nil
            nextStory = now + Self.deskQuiet
            slipLookUntil = 0
            previewActor = nil
            if character == .rascal && affection.isActive { affection.reset() }
            let canDeal = mahjong && !moving && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            deskScene.keyDown(isReturn: code == 36 || code == 76, mahjong: canDeal, at: now)
        } else if !perched { noteTyping(at: now, demo: true) }
        let canHurry = typingStroke && !moving && combo == nil && deskScene.frame(at: now) == nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        tapPaw(keyIndex: code, rightHand: rightHand, at: now, countsTowardTempo: canHurry)
        if physical && typingStroke && plush.recovering(at: now) {
            // Sample the burst here. A small mouse movement can cancel the
            // panting pose, but should not cut short a pause to think.
            typingPause = .burst
        }
        let catchingBreath = tempo.takesPriority(at: now)
        if catchingBreath {
            echo.cancel()
            if affection.isActive { affection.reset() }
        }
        if showsBubbles {
            let taken = physical && !catchingBreath && !moving && combo == nil && deskScene.frame(at: now) == nil &&
                affection.offerBubble(label: label, lane: nextLane, character: actor, at: now)
            showBubble(taken ? nil : label, at: now)
        }
    }

    private func showBubble(_ label: String?, at now: TimeInterval) {
        bubbles.removeAll { $0.lane == nextLane }
        if let label { bubbles.append(Bubble(label: label, lane: nextLane, born: now)) }
        nextLane = (nextLane + 1) % 4
        needsDisplay = true
    }

    private func tapPaw(keyIndex: Int?, rightHand: Bool, at now: TimeInterval, countsTowardTempo: Bool = false) {
        let right = PetKeyboard.usesScreenRightPaw(for: keyIndex, rightHand: rightHand)
        let origin = strokePoint(right: right, at: now)
        if countsTowardTempo { tempo.strike(right: right, at: now) }
        else { tempo.releasePaw(right: right, at: now) }
        let speed = tempo.pose(at: now).urgency
        if actor == .rascal {
            plush.tap(right, urgency: countsTowardTempo ? speed : 0, at: now)
            // The input callback can draw before the next tick, just as sound starts.
            deskPlate = plush.desk(at: now, eyes: 22, usingMouse: false, reduced: reducedMotion)
        }
        if right {
            rightStart = origin
            rightSpeed = speed
            lastRightPress = now
            rightKey = keyIndex
        } else {
            wheel = MouseWheelMotion()
            leftStart = origin
            leftSpeed = speed
            lastLeftPress = now
            leftKey = keyIndex
        }
        lastKeyPress = now
        self.keyIndex = keyIndex
        needsDisplay = true
    }

    func clearBubbles() {
        affection.clearBubble()
        bubbles.removeAll(keepingCapacity: true)
        needsDisplay = true
    }

    func clearKeyFeedback() {
        resetPlay()
        combo = nil
        clearBubbles()
        keyIndex = nil
        leftKey = nil
        rightKey = nil
        lastKeyPress = -.infinity
        lastTyping = -.infinity
        typingPause = .ordinary
        lastLeftPress = -.infinity
        lastRightPress = -.infinity
        needsDisplay = true
    }

    private func resetPlay() {
        vignette = nil
        pendingSwipe = nil
        swipeStart = -.infinity
        let now = ProcessInfo.processInfo.systemUptime
        nextStory = perched ? windowPace.onArrival(at: now) : now + Self.deskQuiet
        tempo = TypingTempo()
        plush = PlushMotion()
        deskPlate = PlushPlate(.desk, 22)
        leftSpeed = 0
        rightSpeed = 0
        wheel = MouseWheelMotion()
        deskScene.reset()
        affection.reset()
        echo.cancel()
        previewActor = nil
        lastTick = nil
        slipLookUntil = 0
        needsDisplay = true
    }

    func recordBeat(eligible: Bool, at now: TimeInterval) {
        guard !moving else { return }
        echo.record(eligible: eligible, at: now)
    }

    func scroll(down: CGFloat, at now: TimeInterval) {
        guard !moving, combo == nil, down.isFinite, abs(down) > 0.01,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        tempo = TypingTempo()
        plush = PlushMotion()
        if perched {
            // Scroll takes precedence over the reading props. Coalesce trackpad
            // events and put the extended paw back before using the other one.
            vignette?.stopReading(at: now)
            nextStory = max(nextStory, now + 2.5)
            if now - swipeStart >= 0.94 {
                swipeStart = now
                pageTurn = down
                pendingSwipe = nil
            } else if now - swipeStart < 0.10 {
                pageTurn = down
            } else {
                pendingSwipe = down.sign != pageTurn.sign ? down : nil
            }
            lastPageTurn = now
            needsDisplay = true
            return
        }
        if walkPhase != nil { onReturnToDesk?() }
        if vignette != nil {
            vignette = nil
            previewActor = nil
        }
        nextStory = now + Self.deskQuiet
        deskScene.scroll(down: down, character: actor, at: now)
        if deskScene.frame(at: now)?.leftToe == nil {
            wheel.scroll(down: down, at: now)
        } else {
            wheel = MouseWheelMotion()
        }
        echo.cancel()
        needsDisplay = true
    }

    func preview(_ play: PetPlay, at now: TimeInterval) {
        if perched || walkPhase != nil { onReturnToDesk?() }
        clearKeyFeedback()
        switch play {
        case .theft:
            previewActor = .raccoon
            deskScene.preview(.theft, at: now)
        case .rascalTheft:
            previewActor = .rascal
            deskScene.preview(.theft, character: .rascal, at: now)
        case .fishing:
            previewActor = .otter
            deskScene.preview(.fishing, at: now)
        case .stash:
            previewActor = .rascal
            deskScene.preview(.stash, at: now)
        case .yarn:
            previewActor = .cat
            deskScene.preview(.yarn, at: now)
        case .mahjong: deskScene.preview(.mahjong, at: now)
        case .echo: echo.startDemo(at: now)
        case .petting:
            // The first frame has zero elapsed time, before the touch ramps up.
            noteTyping(at: now, demo: true)
            affection.previewTouch(character: actor, at: now)
        case .bubble:
            // A preview is explicitly requested, even when ordinary key labels are hidden.
            _ = affection.offerBubble(label: actor == .cat ? "空格" : "B", lane: nextLane,
                                      character: actor, at: now, force: true)
        }
        needsDisplay = true
    }

    func isBusyForTravel(at now: TimeInterval) -> Bool {
        moving || isTrackingPetPointer || vignette != nil || combo != nil ||
        deskScene.frame(at: now) != nil || affection.isActive || echo.isPlaying ||
        (actor == .rascal && plush.recovering(at: now)) ||
        tempo.takesPriority(at: now) || now - lastKeyPress < 1.2 || now - wheel.lastInput < 0.7
    }

    func readyToRead(at now: TimeInterval, pageTurn: Bool = false) -> Bool {
        // A confirmed page turn can skip the typing pause, but never
        // interrupt a performance the user explicitly requested.
        let pause = typingPause == .burst ? 3.2 : 1.5
        return ((pageTurn && typingPause != .demo) || now >= lastTyping + pause) &&
        (vignette == nil || automaticStory) && combo == nil &&
        previewActor == nil && deskScene.frame(at: now) == nil && !echo.isPlaying && !affection.isActive
    }

    func playVignette(_ kind: RascalVignette.Kind, at now: TimeInterval, automatic: Bool = false) {
        guard !KeyboardInput.isSecureInput else { return }
        if walkPhase != nil || (perched && kind.trigger != .reading) { onReturnToDesk?() }
        clearKeyFeedback()
        if character != .rascal { previewActor = .rascal }
        let story = RascalVignette(kind, at: now)
        vignette = story
        automaticStory = automatic
        lastStory = kind
        nextStory = perched ? windowPace.afterShow(endingAt: story.endsAt, automatic: automatic)
                            : story.endsAt + Double.random(in: 10...18)
        needsDisplay = true
    }

    private func nextVignette(_ trigger: RascalVignette.Trigger, at now: TimeInterval, automatic: Bool = false) {
        var deck = decks[trigger] ?? []
        if deck.isEmpty {
            // Click tricks can also surprise the user at the desk. The
            // click deck itself stays independent and always responds.
            deck = RascalVignette.Kind.allCases.filter {
                $0.trigger == trigger || (trigger == .idle && $0.trigger == .click)
            }.shuffled()
        }
        if deck.count > 1, deck.last == lastStory { deck.swapAt(0, deck.count - 1) }
        guard let kind = deck.popLast() else { return }
        decks[trigger] = deck
        playVignette(kind, at: now, automatic: automatic)
    }

    private func updatePlay(cursor: CGPoint, eyes: CGPoint, at now: TimeInterval) {
        guard !moving, combo == nil else { return }
        if let lastTick, now - lastTick > 2 { resetPlay() }
        lastTick = now
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let story = vignette {
            needsDisplay = true
            if now < story.endsAt { return }
            vignette = nil
            previewActor = nil
        }
        if walkPhase != nil { return }
        if perched {
            if let pendingSwipe, now - swipeStart >= 0.94 {
                swipeStart = now
                pageTurn = pendingSwipe
                self.pendingSwipe = nil
            }
            if now - lastPageTurn < 0.9 { needsDisplay = true }
            if !reduced && now >= nextStory && !isTrackingPetPointer {
                nextVignette(.reading, at: now, automatic: true)
            }
            return
        }
        let wasPerforming = deskScene.frame(at: now) != nil || previewActor != nil
        let inReach = hypot(cursor.x - eyes.x, cursor.y - eyes.y) < 95
        deskScene.update(character: actor, cursorNear: inReach,
                         canStartIdle: !reduced && !affection.isActive && !echo.isPlaying && now - wheel.lastInput >= 0.43, at: now)
        if deskScene.frame(at: now) != nil {
            echo.cancel()
            if affection.isActive { affection.reset() }
            needsDisplay = true
            return
        }
        if wasPerforming {
            previewActor = nil
            nextStory = max(nextStory, now + 4)
            needsDisplay = true
        }
        if tempo.takesPriority(at: now) || (actor == .rascal && plush.recovering(at: now)) { return }
        if affection.update(cursor: cursor, eyeCenter: eyes, character: actor, at: now, reducedMotion: reduced) {
            needsDisplay = true
        }
        if affection.isPetting { echo.cancel() }
        if actor == .rascal && !reduced && now >= nextStory && !inReach && !isBusyForTravel(at: now) {
            nextVignette(.idle, at: now, automatic: true)
            return
        }
        if let beat = echo.nextTap(at: now) {
            if beat.isSlip {
                slipGaze = CGVector(dx: PetKeyboard.usesScreenRightPaw(for: beat.keyCode, rightHand: beat.rightHand) ? 0.55 : -0.55, dy: -1)
                slipLookUntil = now + 0.38
            }
            tapPaw(keyIndex: beat.keyCode, rightHand: beat.rightHand, at: now)
            onEchoTap?(beat.label, beat.keyCode, beat.gain)
        }
    }

    func update(at now: TimeInterval, allowPlay: Bool = true) {
        guard let window, window.isVisible else { return }

        let cursor = NSEvent.mouseLocation
        let activePointer = updateMouse(at: now, cursor: cursor)
        if let effect = combo {
            if now - effect.born >= ComboArt.duration { combo = nil }
            needsDisplay = true
        }
        let eyes = CatArt.eyeCenter(mouseReach: mouseReach, character: actor, perched: perched)
        if allowPlay {
            let local = convert(window.convertPoint(fromScreen: cursor), from: nil)
            updatePlay(cursor: local, eyes: eyes, at: now)
        }
        let eyeCenter = window.convertPoint(toScreen: convert(eyes, to: nil))
        let dx = cursor.x - eyeCenter.x
        let dy = cursor.y - eyeCenter.y
        let distance = max(36, hypot(dx, dy))
        let change = CGVector(dx: dx / distance - gaze.dx, dy: dy / distance - gaze.dy)
        if abs(change.dx) + abs(change.dy) > 0.01 {
            gaze.dx += change.dx * 0.28
            gaze.dy += change.dy * 0.28
            needsDisplay = true
        }

        let blinkAge = now - nextBlink
        let newBlink: CGFloat = (0...0.18).contains(blinkAge) ? sin(.pi * blinkAge / 0.18) : 0
        if blinkAge > 0.18 { nextBlink = now + Double.random(in: 3.2...6.0) }
        if newBlink != blink {
            blink = newBlink
            needsDisplay = true
        }

        // A sub-point breath only needs a few fresh idle frames per second.
        if now - lastBreathSample >= 0.20 {
            lastBreathSample = now
            reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let phase = now * (2 * .pi / 4.7)
            let sample = reducedMotion ? 0 : (sin(phase) * 0.91 + sin(2 * phase - 0.4) * 0.09)
            let newBreath = CGFloat((sample * 8).rounded() / 8)
            if newBreath != breath {
                breath = newBreath
                needsDisplay = true
            }
        }

        let currentTempo = allowPlay && !reducedMotion ? tempo.pose(at: now) : .init()
        if currentTempo != sampledTempo {
            sampledTempo = currentTempo
            needsDisplay = true
        }

        if actor == .rascal {
            let look = now < slipLookUntil ? slipGaze : gaze
            let eyes = PlushPlate.eyes(x: look.dx, y: look.dy, blink: blink)
            let previousReach = plush.reach
            let previousLean = plush.lean
            let plate = perched
                ? PlushMotion.onWindow(elapsed: now - perchedSince, scrollAge: now - swipeStart,
                                       down: pageTurn > 0, reduced: reducedMotion)
                : plush.desk(at: now, eyes: eyes, usingMouse: activePointer && !affection.isActive
                             && vignette == nil && deskScene.frame(at: now) == nil, reduced: reducedMotion,
                             press: mousePress)
            if plate != deskPlate || previousReach != plush.reach || previousLean != plush.lean {
                deskPlate = plate
                needsDisplay = true
            }
        }

        let hadBubbles = !bubbles.isEmpty
        bubbles.removeAll { now - $0.born >= 0.82 }
        if now - lastKeyPress >= 0.15 { keyIndex = nil }
        if now - lastLeftPress >= 0.22 { leftKey = nil }
        if now - lastRightPress >= 0.22 { rightKey = nil }
        let pressing = now - lastKeyPress < 0.22
        if hadBubbles || pressing || activePress { needsDisplay = true }
        activePress = pressing
    }

    private func updateMouse(at now: TimeInterval, cursor: NSPoint) -> Bool {
        let previous = cursorSample
        cursorSample = (cursor, now)
        if !moving, let previous, now - previous.time < 0.15 {
            let dx = cursor.x - previous.location.x
            let dy = cursor.y - previous.location.y
            if hypot(dx, dy) >= 0.5 {
                lastMouseMovement = now
                mouseTarget.dx = min(6, max(-6, mouseTarget.dx * 0.72 + dx * 0.45))
                mouseTarget.dy = min(4, max(-4, mouseTarget.dy * 0.72 + dy * 0.45))
            }
        }

        let clickAge = min(
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown),
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown)
        )
        let clicking = (0...0.16).contains(clickAge)
        let recentlyClicked = (0...0.42).contains(clickAge)
        let holding = NSEvent.pressedMouseButtons & 0b11 != 0
        let rolling = now - wheel.lastInput < 0.43 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if rolling { needsDisplay = true }
        let lastPointerAction = recentlyClicked ? max(lastMouseMovement, now - clickAge) : lastMouseMovement
        let lastMouseAction = max(lastPointerAction, rolling ? wheel.lastInput : -.infinity)
        // A front-facing pet's right paw is on the left side of the drawing.
        let mousePawKeyAge = now - lastLeftPress
        let typingWithMousePaw = mousePawKeyAge < 0.11 || (mousePawKeyAge < 0.22 && lastLeftPress > lastMouseAction)
        let usingMouse = !moving && !typingWithMousePaw && (now - lastMouseAction < 0.48 || holding)
        if !usingMouse { mouseTarget = .zero }

        if usingMouse && lastMouseAction > lastKeyPress { tempo = TypingTempo() }
        let reachSpeed: CGFloat = rolling ? 0.73 : 0.42
        let reach = approach(mouseReach, toward: usingMouse ? 1 : 0, fraction: usingMouse ? reachSpeed : 0.28)
        let click = approach(mousePress, toward: usingMouse && (clicking || holding) ? 1 : 0, fraction: 0.6)
        let offset = CGVector(
            dx: approach(mouseOffset.dx, toward: mouseTarget.dx, fraction: 0.44),
            dy: approach(mouseOffset.dy, toward: mouseTarget.dy, fraction: 0.44)
        )
        if mouseReach != reach || mouseOffset != offset || mousePress != click {
            mouseReach = reach
            mouseOffset = offset
            mousePress = click
            needsDisplay = true
        }
        // A fading reach from before the last keystroke must not cancel panting.
        return usingMouse && (lastMouseAction > lastKeyPress || holding)
    }

    private func approach(_ value: CGFloat, toward target: CGFloat, fraction: CGFloat) -> CGFloat {
        let difference = target - value
        return abs(difference) < 0.025 ? target : value + difference * fraction
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let unit = context.convertToDeviceSpace(CGSize(width: 1, height: 0))
        artworkScale = max(1, hypot(unit.width, unit.height))
        context.clear(bounds)
        let now = ProcessInfo.processInfo.systemUptime
        drawPet(in: context, at: now)
        for bubble in bubbles {
            PetBubbleArt.draw(label: bubble.label, lane: bubble.lane, age: now - bubble.born, pet: actor, in: context)
        }
        affection.drawBubble(in: context, at: now, mouseReach: mouseReach, layer: .afterPaws)
        if let effect = combo {
            ComboArt.draw(effect.trick, age: now - effect.born, reducedMotion: effect.reducedMotion, in: context)
        }

        if moving {
            NSColor(srgbRed: 0.53, green: 0.86, blue: 0.60, alpha: 0.85).setStroke()
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 5), xRadius: 21, yRadius: 21)
            outline.lineWidth = 1.5
            outline.setLineDash([4, 4], count: 2, phase: 0)
            outline.stroke()
        }
    }

    private func drawPet(in context: CGContext, at now: TimeInterval) {
        let leftAge = now - lastLeftPress
        let rightAge = now - lastRightPress
        let story = vignette.flatMap { $0.pose(at: reducedMotion ? $0.stillTime : now) }
        var pose = story?.affection ?? affection.pose(at: now)
        if let story, let target = pose.gaze {
            pose.gaze = CGVector(dx: target.dx + gaze.dx * (1-story.alpha),
                                 dy: target.dy + gaze.dy * (1-story.alpha))
        }
        let scene = deskScene.frame(at: now)
        if actor == .rascal {
            if let walkPhase {
                PlushArt.drawWalk(phase: walkPhase, in: context)
            } else if let story, story.kind == .box || story.kind == .firefly {
                let rest = deskPlate.pose == .reading ? deskPlate : PlushPlate(.reading, 75)
                story.drawFeature(in: context, rest: rest, perched: perched)
            } else if perched {
                let rest = deskPlate.pose == .reading ? deskPlate : PlushPlate(.reading, 75)
                if let story { story.drawOnWindow(in: context, rest: rest) }
                else { PlushArt.draw(rest, in: context) }
            } else if let progress = scene?.stolenKeyProgress {
                PlushArt.draw(.animated(.theft, progress: progress), in: context)
            } else if story != nil || scene != nil || pose.leftToe != nil || pose.rightToe != nil {
                PlushArt.drawProps(in: context, gaze: gaze, blink: blink, pose: pose, scene: scene) {
                    story?.drawBehindPaws(in: context)
                    affection.drawBubble(in: context, at: now, layer: .beforePaws)
                }
            } else if affection.isPetting {
                PlushArt.draw(PlushPlate(.desk, PlushPlate.eyes(x: gaze.dx, y: gaze.dy, blink: pose.blink)), in: context)
            } else {
                PlushDesk.draw(deskPlate, motion: plush, offset: mouseOffset, press: mousePress, in: context)
            }
            return
        }
        let performance = reducedMotion || scene != nil || combo != nil ? TypingTempo.Pose() : tempo.pose(at: now)
        let weight = reducedMotion ? 0 : pawAmount(rightAge - 0.012, speed: rightSpeed) - pawAmount(leftAge - 0.012, speed: leftSpeed)
        CatArt.draw(
            in: context,
            gaze: now < slipLookUntil ? slipGaze : gaze,
            blink: blink,
            leftPress: pawAmount(leftAge, speed: leftSpeed),
            rightPress: pawAmount(rightAge, speed: rightSpeed),
            keyIndex: now - lastKeyPress < 0.15 ? keyIndex : nil,
            leftKey: leftKey,
            rightKey: rightKey,
            mouseReach: mouseReach,
            mouseOffset: mouseOffset,
            mousePress: mousePress, wheel: reducedMotion ? .init() : wheel.pose(at: now),
            character: actor, scene: scene, affection: pose, life: breath, typingWeight: weight, tempo: performance,
            leftOrigin: leftAge < downstroke(speed: leftSpeed) ? leftStart : nil,
            rightOrigin: rightAge < downstroke(speed: rightSpeed) ? rightStart : nil,
            underPaws: { self.affection.drawBubble(in: $0, at: now, mouseReach: self.mouseReach, layer: .beforePaws) }
        )
    }

    func isPetPoint(_ local: CGPoint) -> Bool {
        if moving { return bounds.contains(local) }
        guard bounds.contains(local) else { return false }
        if actor == .rascal, let pixelProbe {
            let now = ProcessInfo.processInfo.systemUptime
            return pixelProbe.contains(local, scale: artworkScale) { drawPet(in: $0, at: now) }
        }
        let walking = walkPhase != nil
        if hitMask?.character != actor || hitMask?.perched != perched || hitMask?.walking != walking {
            hitMask = PetHitMask(character: actor, perched: perched, walking: walking)
        }
        return hitMask?.contains(local) ?? false
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, isPetPoint(convert(event.locationInWindow, from: nil)) else { return }
        if event.modifierFlags.contains(.control) { onContextMenu?(event); return }
        pointerStart = (window.convertPoint(toScreen: event.locationInWindow), window.frame.origin)
        draggingPet = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, var start = pointerStart else { return }
        let mouse = window.convertPoint(toScreen: event.locationInWindow)
        let dx = mouse.x - start.mouse.x, dy = mouse.y - start.mouse.y
        if !draggingPet {
            guard hypot(dx, dy) >= 3 else { return }
            draggingPet = true
            clearKeyFeedback()
            onDragStart?()
            // Ending a walk moves the wide panel back under the cat.
            // Carry that new origin through every subsequent drag event.
            start.origin = window.frame.origin
            pointerStart = start
        }
        window.setFrameOrigin(CGPoint(x: start.origin.x + dx, y: start.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        guard pointerStart != nil else { return }
        pointerStart = nil
        if draggingPet {
            draggingPet = false
            onDragEnd?()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard !moving, !KeyboardInput.isSecureInput, now - lastClickPlay > 0.35 else { return }
        lastClickPlay = now
        if let story = vignette, story.kind == .box, now < story.endsAt {
            if vignette?.catchInBox(at: now, reducedMotion: reducedMotion) == true { needsDisplay = true }
            return
        }
        if actor == .rascal { nextVignette(perched ? .reading : .click, at: now) }
        else { preview(.petting, at: now) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isPetPoint(convert(event.locationInWindow, from: nil)) else { return }
        onContextMenu?(event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func downstroke(speed: CGFloat) -> TimeInterval { 0.035 - 0.012 * speed }

    private func pawAmount(_ age: TimeInterval, speed: CGFloat) -> CGFloat {
        let end = 0.22 - 0.095 * speed
        guard age >= 0, age < end else { return 0 }
        let down = downstroke(speed: speed)
        let release = 0.154 - 0.084 * speed
        let phase = age < down ? age / down : min(1, (end - age) / release)
        return CGFloat(phase * phase * (3 - 2 * phase))
    }

    // Fast consecutive strokes begin at the visible fingertip, including its rebound.
    private func strokePoint(right: Bool, at now: TimeInterval) -> CGPoint {
        let performance = reducedMotion ? TypingTempo.Pose() : tempo.pose(at: now)
        let perch = CatArt.typingPerch(right: right, rest: performance.rest)
        let speed = right ? rightSpeed : leftSpeed
        let age = now - (right ? lastRightPress : lastLeftPress)
        let start = age < downstroke(speed: speed) ? (right ? rightStart : leftStart) : nil
        var point = CatArt.keyContact(rest: perch, key: right ? rightKey : leftKey, press: pawAmount(age, speed: speed), origin: start)
        point.y += CatArt.typingLift(right ? performance.rightLift : performance.leftLift)
        return point
    }
}
