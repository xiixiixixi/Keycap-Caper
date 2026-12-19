import AppKit

private final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private static let title = "Keycap Caper（键帽大盗）"
    private enum Setting {
        static let character = "petCharacter"
        static let switchStyle = "switchStyle"
        static let hidesBubbles = "hidesBubbles"
        static let hidesCombos = "hidesCombos"
        static let lastGuideBuild = "lastGuideBuild"
    }

    private let keyboard = KeyboardInput()
    private let defaults = UserDefaults.standard
    private lazy var sound = KeySound(style: defaults.string(forKey: Setting.switchStyle)
        .flatMap(SwitchStyle.init(rawValue:)) ?? .red)
    private let view = PetView(frame: NSRect(origin: .zero, size: CatArt.size))
    private let panel = PetPanel(
        contentRect: NSRect(origin: .zero, size: CatArt.size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private lazy var placement = PetPlacement(panel: panel, view: view, defaults: defaults)
    private var status: NSStatusItem!
    private var statusIcon: NSImage?
    private var updateItem: NSMenuItem!
    private let trickBook = TrickBook()
    @MainActor private lazy var updater = AppUpdater()
    @MainActor private lazy var soundLibrary = SoundLibrary(
        available: { [unowned self] in self.sound.availableStyles },
        refresh: { [unowned self] in
            self.sound.refreshInstalledStyles()
            self.rebuildSoundMenu()
        },
        audition: { [unowned self] style in self.chooseSound(style) }
    )
    private lazy var permissionGuide = PermissionGuide { [weak self] in
        guard KeyboardInput.hasPermission else { return .needsPermission }
        guard let self else { return .waitingForListener }
        if !self.panel.isVisible { return .petHidden }
        return self.keyboard.isListening ? .listening : .waitingForListener
    }
    private var comboItem: NSMenuItem!
    private var visibilityItem: NSMenuItem!
    private var moveItem: NSMenuItem!
    private let characterMenu = NSMenu(title: "选择搭档")
    private let switchMenu = NSMenu(title: "轴体音效")
    private var bubblesItem: NSMenuItem!
    private var timer: Timer?
    private var nextPermissionCheck: TimeInterval = 0
    private var wasSecure = false
    private var demoTimers: [Timer] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpPanel()
        setUpMenu()
        updater.onAvailableVersion = { [weak self] version in self?.showUpdateHint(version) }
        updater.startAutomaticChecks()

        keyboard.onKey = { [weak self] label, index, rightPaw, keyCode, typingStroke in
            guard let self, !self.placement.trackingMenu else { return }
            self.showKey(label, index: index, rightPaw: rightPaw, keyCode: keyCode, typingStroke: typingStroke)
        }
        keyboard.onTypingRepeat = { [weak self] in
            guard let self, self.panel.isVisible, !self.placement.trackingMenu else { return }
            self.view.noteTyping(at: ProcessInfo.processInfo.systemUptime)
        }
        keyboard.onRhythmInput = { [weak self] eligible in
            guard let self, self.panel.isVisible, !self.placement.trackingMenu else { return }
            self.placement.recordBeat(eligible: eligible, at: ProcessInfo.processInfo.systemUptime)
        }
        keyboard.onScroll = { [weak self] down in
            guard let self, self.panel.isVisible else { return }
            self.placement.scroll(down: down, at: ProcessInfo.processInfo.systemUptime)
        }
        view.onEchoTap = { [weak self] label, code, gain in
            self?.sound.play(label, keyCode: code, volume: gain)
        }
        keyboard.onCombo = { [weak self] trick in
            guard let self, self.panel.isVisible, !self.placement.trackingMenu, self.view.showsCombos else { return }
            self.view.showCombo(trick)
        }
        checkPermission()

        let timer = Timer(timeInterval: 1 / 36, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if !KeyboardInput.hasPermission && defaults.string(forKey: Setting.lastGuideBuild) != build {
            defaults.set(build, forKey: Setting.lastGuideBuild)
            DispatchQueue.main.async { [weak self] in self?.permissionGuide.present(activate: false) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        updater.stopAutomaticChecks()
        cancelDemo()
        keyboard.stop()
        sound.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.orderFrontRegardless()
        checkPermission()
        if KeyboardInput.hasPermission { trickBook.present(character: view.character) }
        else { permissionGuide.present() }
        return true
    }

    func menuWillOpen(_ menu: NSMenu) {
        placement.trackingMenu = true
        for choice in menu.items {
            if choice.action == #selector(toggleSound) { choice.state = sound.volume.muted ? .off : .on }
            (choice.view as? SoundVolumeView)?.refresh()
            if choice.action == #selector(toggleReading) { choice.state = placement.followsBrowser ? .on : .off }
            if choice.action == #selector(toggleWalks) { choice.state = placement.walks ? .on : .off }
        }
        checkPermission()
        visibilityItem.title = panel.isVisible ? "隐藏搭档" : "显示搭档"
        moveItem.title = view.moving ? "固定搭档位置" : "移动搭档"
        updateSwitchCheckmark()
        bubblesItem.state = view.showsBubbles ? .on : .off
        comboItem.state = view.showsCombos ? .on : .off
    }

    func menuDidClose(_ menu: NSMenu) { placement.trackingMenu = false }

    private func setUpPanel() {
        panel.title = Self.title
        panel.contentView = view
        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isMovable = true
        panel.ignoresMouseEvents = true
        view.showsBubbles = !defaults.bool(forKey: Setting.hidesBubbles)
        view.showsCombos = !defaults.bool(forKey: Setting.hidesCombos)
        // 2.9 kept its separate player selection outside the regular companion menu.
        let legacySelection = "plushCompanion"
        if defaults.bool(forKey: legacySelection) {
            defaults.set(PetCharacter.rascal.rawValue, forKey: Setting.character)
            defaults.removeObject(forKey: legacySelection)
        }
        view.character = defaults.string(forKey: Setting.character).flatMap(PetCharacter.init(rawValue:)) ?? .rascal

        view.onDragStart = { [weak self] in self?.placement.dragStarted() }
        view.onDragEnd = { [weak self] in self?.placement.dragEnded() }
        view.onReturnToDesk = { [weak self] in self?.placement.returnToDesk() }
        view.onContextMenu = { [weak self] event in self?.showPetMenu(event) }
        placement.restore()
        panel.orderFrontRegardless()
    }

    private func setUpMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            // Use the same full-color artwork as Finder, including its high-resolution representations.
            let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
            icon.isTemplate = false
            icon.size = NSSize(width: 23, height: 23)
            statusIcon = icon
            button.image = icon
            button.imageScaling = .scaleProportionallyDown
            button.setAccessibilityLabel(Self.title)
            button.toolTip = Self.title
        }

        let menu = NSMenu(title: Self.title)
        menu.delegate = self
        let title = NSMenuItem(title: Self.title, action: nil, keyEquivalent: "")
        menu.addItem(title)
        menu.addItem(.separator())
        let characterItem = NSMenuItem(title: characterMenu.title, action: nil, keyEquivalent: "")
        for character in PetCharacter.allCases {
            let choice = item(character.menuTitle, #selector(selectCharacter(_:)))
            choice.representedObject = character.rawValue
            choice.state = character == view.character ? .on : .off
            characterMenu.addItem(choice)
        }
        characterItem.submenu = characterMenu
        menu.addItem(characterItem)
        let plays = NSMenu(title: "互动玩法")
        for play in PetPlay.allCases {
            let choice = item(play.title, #selector(tryPlay(_:)))
            choice.representedObject = play.rawValue
            plays.addItem(choice)
        }
        let playItem = NSMenuItem(title: plays.title, action: nil, keyEquivalent: "")
        playItem.submenu = plays
        menu.addItem(playItem)
        addRascalMenu(to: menu)
        menu.addItem(item("组合技图鉴…", #selector(openTrickBook)))
        menu.addItem(item("试听并看看动作", #selector(playDemo)))
        visibilityItem = item("隐藏搭档", #selector(toggleVisibility))
        moveItem = item("移动搭档", #selector(toggleMove))
        menu.addItem(visibilityItem)
        menu.addItem(moveItem)
        menu.addItem(item("放回右下角", #selector(resetPosition)))
        menu.addItem(.separator())
        let switchItem = NSMenuItem(title: "轴体音效", action: nil, keyEquivalent: "")
        rebuildSoundMenu()
        switchItem.submenu = switchMenu
        menu.addItem(switchItem)
        addSoundControls(to: menu)
        bubblesItem = item("显示按键气泡", #selector(toggleBubbles))
        menu.addItem(bubblesItem)
        comboItem = item("展示快捷键组合技", #selector(toggleCombos))
        menu.addItem(comboItem)
        menu.addItem(.separator())
        menu.addItem(item("输入监控授权向导…", #selector(openInputSettings)))
        updateItem = item("检查更新…", #selector(checkUpdates))
        menu.addItem(updateItem)
        menu.addItem(.separator())
        menu.addItem(item("退出键帽大盗", #selector(quit)))
        status.menu = menu
    }

    private func showUpdateHint(_ version: String?) {
        let label = version.map { "发现新版 " + $0 + "…" } ?? "检查更新…"
        updateItem.title = label
        guard let button = status.button, let icon = statusIcon else { return }
        let hint = version.map { Self.title + "，可更新到 " + $0 } ?? Self.title
        button.toolTip = hint
        button.setAccessibilityLabel(hint)
        guard version != nil else { button.image = icon; return }
        button.image = NSImage(size: icon.size, flipped: false) { rect in
            icon.draw(in: rect)
            let dot = NSBezierPath(ovalIn: NSRect(x: rect.maxX - 8, y: rect.maxY - 8, width: 7, height: 7))
            NSColor.systemRed.setFill()
            dot.fill()
            NSColor.white.setStroke()
            dot.lineWidth = 1
            dot.stroke()
            return true
        }
    }

    private func addRascalMenu(to menu: NSMenu) {
        let scenes = NSMenu(title: "小坏蛋的小剧场")
        for kind in RascalVignette.Kind.allCases {
            let entry = item(kind.title, #selector(tryVignette(_:)))
            entry.representedObject = kind
            scenes.addItem(entry)
        }
        let sceneItem = NSMenuItem(title: scenes.title, action: nil, keyEquivalent: "")
        sceneItem.submenu = scenes
        menu.addItem(sceneItem)
        menu.addItem(item("现在趴到浏览器窗口", #selector(readNow)))
        menu.addItem(item("自动陪我看浏览器", #selector(toggleReading)))
        menu.addItem(item("现在走两步", #selector(walkNow)))
        menu.addItem(item("偶尔自己散步", #selector(toggleWalks)))
    }

    private func showPetMenu(_ event: NSEvent) {
        let menu = NSMenu(title: Self.title)
        menu.delegate = self
        addRascalMenu(to: menu)
        menu.addItem(.separator())
        addSoundControls(to: menu)
        menu.addItem(.separator())
        menu.addItem(item("放回右下角", #selector(resetPosition)))
        menu.addItem(item("隐藏搭档", #selector(toggleVisibility)))
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(readNow), #selector(toggleReading), #selector(walkNow), #selector(toggleWalks):
            return view.character == .rascal
        default: return true
        }
    }

    @objc private func tryVignette(_ sender: NSMenuItem) {
        guard let kind = sender.representedObject as? RascalVignette.Kind, !KeyboardInput.isSecureInput else { return }
        if view.moving { setMoving(false) }
        cancelDemo()
        panel.orderFrontRegardless()
        checkPermission()
        view.playVignette(kind, at: ProcessInfo.processInfo.systemUptime)
    }

    @objc private func readNow() {
        panel.orderFrontRegardless()
        checkPermission()
        if view.moving { setMoving(false) }
        placement.readNow()
    }

    @objc private func walkNow() {
        panel.orderFrontRegardless()
        checkPermission()
        if view.moving { setMoving(false) }
        cancelDemo()
        view.clearKeyFeedback()
        placement.walkNow()
    }

    @objc private func toggleReading() { placement.toggleReading() }
    @objc private func toggleWalks() { placement.toggleWalks() }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let result = NSMenuItem(title: title, action: action, keyEquivalent: "")
        result.target = self
        return result
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextPermissionCheck {
            nextPermissionCheck = now + 2
            checkPermission()
        }
        if panel.isVisible {
            let secure = KeyboardInput.isSecureInput
            if secure && !wasSecure { view.clearKeyFeedback() }
            wasSecure = secure
            placement.tick(at: now, allowTravel: !secure)
            view.update(at: now, allowPlay: !secure)
        }
    }

    private func checkPermission() {
        let granted = KeyboardInput.hasPermission
        if granted && panel.isVisible {
            if !keyboard.isListening { keyboard.start() }
        } else if keyboard.isListening {
            keyboard.stop()
            view.clearKeyFeedback()
        }
    }

    private func showKey(_ label: String, index: Int?, rightPaw: Bool, keyCode: Int? = nil, typingStroke: Bool = false) {
        guard panel.isVisible else { return }
        let now = ProcessInfo.processInfo.systemUptime
        view.press(label, keyCode: keyCode, rightHand: rightPaw, at: now,
                   physical: keyCode != nil, mahjong: sound.style == .mahjong, typingStroke: typingStroke)
        sound.play(label, index: index, keyCode: keyCode)
    }

    @objc private func tryPlay(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let play = PetPlay(rawValue: name),
              !KeyboardInput.isSecureInput else { return }
        cancelDemo()
        if view.moving { setMoving(false) }
        panel.orderFrontRegardless()
        checkPermission()
        view.preview(play, at: ProcessInfo.processInfo.systemUptime)
    }

    @objc private func openInputSettings() { permissionGuide.present() }
    @MainActor @objc private func checkUpdates() { updater.show() }
    @MainActor @objc private func getSoundPacks() { soundLibrary.show() }
    @objc private func openTrickBook() { trickBook.present(character: view.character) }
    @objc private func toggleCombos() {
        view.showsCombos.toggle()
        defaults.set(!view.showsCombos, forKey: Setting.hidesCombos)
    }

    @objc private func selectCharacter(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let character = PetCharacter(rawValue: id) else { return }
        placement.returnToDesk()
        view.character = character
        placement.screenChanged()
        trickBook.update(character: character)
        defaults.set(id, forKey: Setting.character)
        for choice in characterMenu.items {
            choice.state = choice === sender ? .on : .off
        }
    }

    @objc private func toggleVisibility() {
        if panel.isVisible {
            cancelDemo()
            sound.stop()
            view.clearKeyFeedback()
            placement.returnToDesk()
            setMoving(false)
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
        checkPermission()
    }

    @objc private func toggleMove() {
        panel.orderFrontRegardless()
        checkPermission()
        setMoving(!view.moving)
    }

    private func setMoving(_ value: Bool) {
        if value { placement.leaveCurrentBrowser() }
        view.moving = value
    }

    @objc private func resetPosition() {
        setMoving(false)
        placement.resetToCorner()
        panel.orderFrontRegardless()
        checkPermission()
    }

    private func addSoundControls(to menu: NSMenu) {
        menu.addItem(item("打字时播放音效", #selector(toggleSound)))
        // Keep the custom row enabled when AppKit validates the menu.
        let control = item("打字音量", #selector(volumeChanged))
        control.view = SoundVolumeView(volume: sound.volume) { [weak self] in self?.volumeChanged() }
        menu.addItem(control)
    }

    @objc private func volumeChanged() {
        // Debounce continuous slider updates so a drag previews one tap.
        cancelDemo()
        guard sound.volume.gain(for: 1) > 0 else { sound.stop(); return }
        let timer = Timer(timeInterval: 0.18, repeats: false) { [weak self] _ in self?.sound.play() }
        RunLoop.main.add(timer, forMode: .common)
        demoTimers.append(timer)
    }

    @objc private func toggleSound() {
        sound.volume.muted.toggle()
        if sound.volume.muted {
            cancelDemo()
            sound.stop()
        }
    }

    private func rebuildSoundMenu() {
        switchMenu.removeAllItems()
        for style in sound.availableStyles {
            let choice = item(style.menuTitle, #selector(selectSwitch(_:)))
            choice.representedObject = style.rawValue
            switchMenu.addItem(choice)
        }
        updateSwitchCheckmark()
        let missing = SwitchStyle.allCases.filter { $0.usesPersonalRecordings && !sound.availableStyles.contains($0) }
        if !missing.isEmpty {
            switchMenu.addItem(.separator())
            switchMenu.addItem(NSMenuItem(title: "从原站获取 · 仅供个人使用", action: nil, keyEquivalent: ""))
            for style in missing {
                let choice = item(style.menuTitle + "（获取）", #selector(getAndPlay(_:)))
                choice.representedObject = style.rawValue
                switchMenu.addItem(choice)
            }
        }
        switchMenu.addItem(.separator())
        switchMenu.addItem(item("获取原版音效…", #selector(getSoundPacks)))
        switchMenu.addItem(item("试听当前轴体", #selector(previewSwitch)))
    }

    private func updateSwitchCheckmark() {
        for choice in switchMenu.items {
            guard let id = choice.representedObject as? String else { continue }
            choice.state = id == sound.style.rawValue ? .on : .off
        }
    }

    @objc private func selectSwitch(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let style = SwitchStyle(rawValue: id) else { return }
        chooseSound(style)
    }

    @MainActor @objc private func getAndPlay(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let style = SwitchStyle(rawValue: id) else { return }
        soundLibrary.show()
        soundLibrary.choose(style)
    }

    @discardableResult private func chooseSound(_ style: SwitchStyle) -> Bool {
        guard sound.availableStyles.contains(style), sound.select(style) else {
            rebuildSoundMenu()
            return false
        }
        defaults.set(style.rawValue, forKey: Setting.switchStyle)
        updateSwitchCheckmark()
        previewSwitch()
        return true
    }

    @objc private func previewSwitch() {
        cancelDemo()
        sound.play()
        for (delay, label) in [(0.16, "J"), (0.39, "空格")] {
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.sound.play(label) }
            RunLoop.main.add(timer, forMode: .common)
            demoTimers.append(timer)
        }
    }

    @objc private func toggleBubbles() {
        view.showsBubbles.toggle()
        defaults.set(!view.showsBubbles, forKey: Setting.hidesBubbles)
    }

    @objc private func playDemo() {
        cancelDemo()
        if view.perched || view.walkPhase != nil { placement.returnToDesk() }
        view.clearKeyFeedback()
        view.noteTyping(at: ProcessInfo.processInfo.systemUptime, demo: true)
        panel.orderFrontRegardless()
        checkPermission()
        let notes: [(String, Int?, Bool)] = [("A", 0, false), ("J", 9, true), ("F", 5, false), ("↵", nil, true)]
        for (offset, note) in notes.enumerated() {
            let timer = Timer(timeInterval: 0.10 + 0.22 * Double(offset), repeats: false) { [weak self] _ in
                self?.showKey(note.0, index: note.1, rightPaw: note.2)
            }
            RunLoop.main.add(timer, forMode: .common)
            demoTimers.append(timer)
        }
    }

    private func cancelDemo() {
        demoTimers.forEach { $0.invalidate() }
        demoTimers.removeAll(keepingCapacity: true)
    }

    @objc private func screenChanged() { placement.screenChanged() }

    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct GreenEyedCat {
    static func main() {
        let app = NSApplication.shared
        let delegate = PetApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
