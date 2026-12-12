import AppKit
import ImageIO

private let title = "毛绒小坏蛋"
private let root = Bundle.main.resourceURL!.appendingPathComponent("Plush", isDirectory: true)
private var now: Double { ProcessInfo.processInfo.systemUptime }
private let ink = NSColor(srgbRed: 0.20, green: 0.14, blue: 0.11, alpha: 1)
private let orange = NSColor(srgbRed: 0.97, green: 0.43, blue: 0.07, alpha: 1)
private let paper = NSColor(srgbRed: 1, green: 0.967, blue: 0.90, alpha: 1)

private func readPlate(_ frame: PlushPlate) -> CGImage? {
    let url = root.appendingPathComponent(frame.file).appendingPathExtension("webp")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
}

final class PlushView: NSView {
    private var motion = PlushMotion()
    private var display: PlushPlate?
    private var image: CGImage?
    private var sceneRect = NSRect.zero
    private var rollingUntil = 0.0
    private var previousMouse = NSEvent.mouseLocation
    private var grabbed: (at: NSPoint, origin: NSPoint)?
    private var dragged = false
    private var choosing = false
    // The main app owns permissions, sound preferences and the only keyboard listener.
    var onClose: (() -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onMute: (() -> Void)?
    var onBeat: ((Int) -> Void)?
    var userMuted = false
    var showsBubbles = true {
        didSet {
            if !showsBubbles {
                bubble = ""
                needsDisplay = true
            }
        }
    }
    private var combo: (trick: ComboTrick, time: Double)?
    private var hintEnds = 0.0
    private var hint = ""
    private var bubbleEnds = 0.0
    private var bubble = ""
    private var lastLabel = ""
    private let bar = NSRect(x: 123, y: 13, width: 314, height: 44)
    private let scenes = NSButton()
    private let toggle = NSButton()
    private let loud = NSButton()
    private let advance = NSButton()
    private let closeButton = NSButton()
    private let interact = NSButton()
    private let hitCanvas = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 368))
        setAccessibilityLabel(title)
        func button(
            _ b: NSButton, _ x: CGFloat, _ width: CGFloat, _ name: String, _ symbol: String,
            _ action: Selector
        ) {
            b.frame = NSRect(x: bar.minX + x, y: bar.minY + 5, width: width, height: 34)
            b.bezelStyle = .regularSquare
            b.isBordered = false
            b.refusesFirstResponder = true
            b.title = ""
            b.toolTip = name
            b.setAccessibilityLabel(name)
            b.contentTintColor = ink
            b.target = self
            b.action = action
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            addSubview(b)
        }
        button(scenes, 7, 121, "选择动作", "chevron.down", #selector(choose))
        scenes.imagePosition = .imageTrailing
        scenes.symbolConfiguration = .init(pointSize: 10, weight: .bold)
        button(toggle, 135, 33, "暂停或继续", "pause.fill", #selector(playPause))
        button(advance, 168, 33, "下一个动作", "forward.end.fill", #selector(nextScene))
        button(interact, 201, 36, "跟随键盘和鼠标", "keyboard", #selector(live))
        button(loud, 237, 34, "开关打字音效", "speaker.wave.2.fill", #selector(mute))
        button(closeButton, 273, 34, "回到原搭档", "xmark", #selector(returnToCompanion))
        for b in [toggle, advance, interact, loud, closeButton] {
            b.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        }
    }
    required init?(coder: NSCoder) { fatalError("Unsupported") }
    func start(showScenes: Bool) {
        let play = showScenes && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        motion.begin(play ? 5 : 0, all: play, now: now)
        previousMouse = NSEvent.mouseLocation
        if showScenes { show("点猫开始互动  ·  右键选动作", seconds: 3.5) }
        refresh()
    }

    func clearInput() {
        bubble = ""
        hint = ""
        rollingUntil = 0
        combo = nil
        grabbed = nil
        motion.begin(0, now: now)
        needsDisplay = true
    }

    func showCombo(_ trick: ComboTrick) {
        combo = (trick, now)
        needsDisplay = true
    }

    private func show(_ message: String, seconds: Double = 1.6) {
        hint = message
        hintEnds = now + seconds
        needsDisplay = true
    }
    private func pointer(_ p: NSPoint, now t: Double) {
        let dx = p.x - previousMouse.x
        let dy = p.y - previousMouse.y
        previousMouse = p
        guard let local = window?.convertPoint(fromScreen: p) else { return }
        let x = max(0, min(8, Int((4 + (local.x - bounds.midX) / 62).rounded())))
        let y = max(0, min(4, Int((2 - (local.y - 230) / 92).rounded())))
        motion.point(
            9 * y + x,
            moved: dx * dx + dy * dy > 5 && !bar.contains(local) && !choosing && grabbed == nil, now: t)
    }
    private func hit(_ p: NSPoint) -> Bool {
        if bar.insetBy(dx: -4, dy: -4).contains(p) { return true }
        guard sceneRect.contains(p), let image, let c = hitCanvas else { return false }
        c.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        c.saveGState()
        c.translateBy(x: -p.x, y: -p.y)
        c.draw(image, in: sceneRect)
        c.restoreGState()
        guard let bytes = c.data else { return false }
        return bytes.load(fromByteOffset: 3, as: UInt8.self) > 54
    }
    func refresh() {
        guard let w = window, !choosing else { return }
        let t = now
        let cursor = NSEvent.mouseLocation
        if let effect = combo {
            if t - effect.time >= ComboArt.duration { combo = nil }
            needsDisplay = true
        }
        if hintEnds < t && !hint.isEmpty {
            hint = ""
            needsDisplay = true
        }
        if bubbleEnds < t && !bubble.isEmpty {
            bubble = ""
            needsDisplay = true
        }
        if motion.interactive && t >= rollingUntil { pointer(cursor, now: t) }
        let frame = motion.advance(t)
        if let i = motion.beat, !userMuted {
            let codes = [0, 38, 2, 40, 49, 37, 1, 32]
            onBeat?(codes[i % codes.count])
        }
        if display != frame {
            if let next = readPlate(frame) {
                image = next
                display = frame
                sceneRect =
                    frame.scene == 5
                    ? NSRect(x: 0, y: 73, width: 560, height: 280)
                    : NSRect(x: 132, y: 45, width: 296, height: 296)
                needsDisplay = true
            } else {
                show("动作文件缺失，请重新打开")
            }
        }
        if grabbed == nil && NSEvent.pressedMouseButtons == 0 {
            let ignore = !hit(w.convertPoint(fromScreen: cursor))
            if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
        }
        updateBar()
    }
    private func updateBar() {
        let name = PlushMotion.titles[display?.scene ?? motion.scene]
        let tag = "\(name).\(motion.paused).\(motion.interactive).\(userMuted).\(motion.slow)"
        guard tag != lastLabel else { return }
        lastLabel = tag
        scenes.attributedTitle = NSAttributedString(
            string: name + "  ",
            attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink])
        let resume = motion.paused || motion.interactive
        toggle.image = NSImage(
            systemSymbolName: resume ? "play.fill" : "pause.fill",
            accessibilityDescription: resume ? "播放" : "暂停")
        toggle.toolTip = motion.interactive ? "从头连播八段" : (motion.paused ? "继续" : "暂停")
        loud.image = NSImage(
            systemSymbolName: userMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            accessibilityDescription: userMuted ? "开启音效" : "静音")
        interact.contentTintColor = motion.interactive ? orange : ink
        toggle.contentTintColor = motion.interactive ? ink : orange
        needsDisplay = true
    }
    private func caption(_ str: String, center: CGPoint, large: Bool = false) {
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: large ? 17 : 12, weight: .semibold),
            .foregroundColor: large ? NSColor.white : paper,
        ]
        let size = (str as NSString).size(withAttributes: style)
        let rect = NSRect(
            x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width,
            height: size.height)
        (large ? orange : ink.withAlphaComponent(0.90)).setFill()
        NSBezierPath(
            roundedRect: rect.insetBy(dx: -11, dy: -5), xRadius: large ? 9 : 14, yRadius: large ? 9 : 14
        ).fill()
        (str as NSString).draw(in: rect, withAttributes: style)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(bounds)
        if let image {
            c.interpolationQuality = .high
            c.setShadow(
                offset: .init(width: 0, height: -2.5), blur: 5,
                color: NSColor.black.withAlphaComponent(0.24).cgColor)
            c.draw(image, in: sceneRect)
        }
        c.setShadow(
            offset: .init(width: 0, height: -2), blur: 7,
            color: NSColor.black.withAlphaComponent(0.24).cgColor)
        paper.setFill()
        NSBezierPath(roundedRect: bar, xRadius: 22, yRadius: 22).fill()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        ink.withAlphaComponent(0.15).setFill()
        NSRect(x: bar.minX + 131, y: bar.minY + 13, width: 1, height: 18).fill()
        if motion.progress > 0 {
            orange.withAlphaComponent(0.78).setFill()
            NSBezierPath(
                roundedRect: NSRect(
                    x: bar.minX + 23, y: bar.minY + 3.5, width: 85 * motion.progress, height: 2), xRadius: 1,
                yRadius: 1
            ).fill()
        }
        if !hint.isEmpty { caption(hint, center: .init(x: 280, y: 350)) }
        if let effect = combo {
            c.saveGState()
            c.translateBy(x: 120, y: 82)
            ComboArt.draw(
                effect.trick, age: now - effect.time,
                reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, in: c)
            c.restoreGState()
        }
        if !bubble.isEmpty { caption(bubble, center: .init(x: 458, y: 264), large: true) }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        grabbed = (NSEvent.mouseLocation, w.frame.origin)
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let drag = grabbed, let w = window else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - drag.at.x
        let dy = p.y - drag.at.y
        guard dragged || hypot(dx, dy) > 3 else { return }
        dragged = true
        var dst = NSPoint(x: drag.origin.x + dx, y: drag.origin.y + dy)
        if let frame = NSScreen.screens.first(where: { $0.frame.contains(p) })?.visibleFrame {
            dst.x = min(max(dst.x, frame.minX), frame.maxX - bounds.width)
            dst.y = min(max(dst.y, frame.minY - 4), frame.maxY - bounds.height + 10)
        }
        w.setFrameOrigin(dst)
    }
    override func mouseUp(with event: NSEvent) {
        if dragged, let w = window { onMove?(w.frame.origin) }
        if grabbed != nil && !dragged { live() }
        grabbed = nil
        dragged = false
    }
    override func rightMouseDown(with event: NSEvent) { showMenu(event) }
    func scroll(down: CGFloat) {
        guard motion.interactive, abs(down) > 0.01 else { return }
        rollingUntil = now + 0.20
        motion.point(down > 0 ? 31 : 13, moved: true, now: now, wheel: true)
        refresh()
    }

    func press(_ label: String, code: Int?, rightHand: Bool, typingStroke: Bool) {
        let t = now
        bubble = showsBubbles ? label : ""
        bubbleEnds = t + 0.48
        hint = ""
        needsDisplay = true
        motion.tap(
            PetKeyboard.usesScreenRightPaw(for: code, rightHand: rightHand), now: t,
            counts: typingStroke && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        refresh()
    }
    private func showMenu(_ event: NSEvent?) {
        choosing = true
        defer {
            choosing = false
            refresh()
        }
        let menu = NSMenu(title: title)
        func add(_ text: String, _ action: Selector, _ tag: Int = 0, _ active: Bool = false) {
            let item = NSMenuItem(title: text, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = active ? .on : .off
            menu.addItem(item)
        }
        add("跟我打字和用鼠标", #selector(live), 0, motion.interactive)
        add("连播八个动作", #selector(all), 0, motion.mode == .all)
        menu.addItem(.separator())
        for i in PlushMotion.order {
            add(
                PlushMotion.titles[i], #selector(selectScene(_:)), i,
                motion.mode == .one && motion.scene == i)
        }
        menu.addItem(.separator())
        add("半速查看动作", #selector(speed), 0, motion.slow)
        add("打字时播放音效", #selector(mute), 0, !userMuted)
        menu.addItem(.separator())
        add("回到原搭档", #selector(returnToCompanion))
        if let e = event {
            NSMenu.popUpContextMenu(menu, with: e, for: self)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: bar.minX, y: bar.maxY + 4), in: self)
        }
    }
    @objc func choose() { showMenu(nil) }
    @objc func selectScene(_ item: NSMenuItem) { chooseScene(item.tag) }
    func chooseScene(_ scene: Int) {
        hint = ""
        bubble = ""
        motion.begin(scene, now: now)
        refresh()
    }
    @objc func playPause() {
        motion.pause(now: now)
        refresh()
    }
    @objc func nextScene() {
        motion.next(now: now)
        refresh()
    }
    @objc func all() {
        motion.begin(5, all: true, now: now)
        refresh()
    }
    @objc func mute() {
        onMute?()
        updateBar()
    }
    @objc func speed() {
        motion.changeSpeed()
        show(motion.slow ? "半速播放" : "原速播放")
    }
    @objc func live() {
        motion.begin(0, now: now)
        previousMouse = NSEvent.mouseLocation
        show(KeyboardInput.hasPermission ? "跟随键盘和鼠标" : "在菜单栏开启输入监控后可跟打", seconds: 2.3)
        refresh()
    }
    @objc func returnToCompanion() { onClose?() }
}
