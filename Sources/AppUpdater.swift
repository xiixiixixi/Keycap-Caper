import AppKit
import Network

@MainActor
final class AppUpdater: NSObject, NSWindowDelegate {
    private let sourceKey = "KeycapCaperUpdateChannel"
    private let officialChannel = CaperUpdateFiles.official
    private var installTask: Task<Void, Never>?
    private let status = NSTextField(labelWithString: "")
    private let notes = NSTextView()
    private let progress = NSProgressIndicator()
    private let source = NSButton(title: "", target: nil, action: nil)
    private let primary = NSButton(title: "", target: nil, action: nil)
    private var window: NSWindow?
    private var release: CaperRelease?
    private var busy = false
    private var installing = false
    private var checkedChannel: URL?
    private var schedule = UpdateSchedule()
    private var networkMonitor: NWPathMonitor?
    private var automaticTimer: Timer?
    private var checkingInBackground = false
    private var canResume = false
    private var needsReview = false
    private var lastOfferedBuild: Int?
    var onAvailableVersion: ((String?) -> Void)?

    private var build: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }

    private var installErrorReceipt: URL {
        CaperRelease.localChannel.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("last-error.txt")
    }

    private var channel: URL {
        let selection = UserDefaults.standard.string(forKey: sourceKey)
        if selection == "local" { return CaperRelease.localChannel }
        if let selection, let url = CaperRelease.remoteURL(selection) { return url }
        return officialChannel
    }

    func startAutomaticChecks() {
        guard networkMonitor == nil else { return }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil)
        let monitor = NWPathMonitor()
        networkMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.schedule.connectionChanged(online: online, at: Date())
                self.armTimer()
            }
        }
        monitor.start(queue: .main)
        checkInBackground()
    }

    func stopAutomaticChecks() {
        automaticTimer?.invalidate()
        automaticTimer = nil
        networkMonitor?.cancel()
        networkMonitor = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func didWake() {
        schedule.wake(at: Date())
        armTimer()
    }

    private func armTimer() {
        guard networkMonitor != nil, !busy || installing, let next = schedule.next else { return }
        automaticTimer?.invalidate()
        let timer = Timer(fireAt: next, interval: 0, target: self, selector: #selector(checkInBackground),
                          userInfo: nil, repeats: false)
        timer.tolerance = min(15, max(0, next.timeIntervalSinceNow * 0.05))
        RunLoop.main.add(timer, forMode: .common)
        automaticTimer = timer
    }

    @objc private func checkInBackground() {
        // A pending offer or an old installer receipt should not block later releases.
        if installing || window?.attachedSheet != nil || (window?.isVisible == true && canResume) {
            schedule.postpone(at: Date())
            armTimer()
            return
        }
        check(inBackground: true)
    }

    func show() {
        if window == nil { makeWindow() }
        if checkingInBackground && !canResume {
            checkingInBackground = false
            release = nil
            checkedChannel = nil
            refreshSourceLabel()
            display(title: "正在检查更新…", detail: "正在读取发布说明并验证签名。", action: "检查中")
        }
        window?.makeKeyAndOrderFront(nil)
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        guard !busy else { return }
        if let release, checkedChannel == channel {
            lastOfferedBuild = release.build
        } else { check() }
    }

    private func detailWithReceipt(_ details: String) -> String {
        let receipt = installErrorReceipt
        guard window?.isVisible == true, let message = try? String(contentsOf: receipt, encoding: .utf8) else {
            return details
        }
        try? FileManager.default.removeItem(at: receipt)
        return "上次安装未完成。" + message + "\n\n" + details
    }

    private func makeWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 315),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window = w
        w.isReleasedWhenClosed = false
        w.title = "应用更新"
        w.delegate = self
        w.center()
        guard let content = w.contentView else { return }

        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 62).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 62).isActive = true
        let heading = NSTextField(labelWithString: "键帽大盗")
        heading.font = .systemFont(ofSize: 24, weight: .bold)
        let installed = NSTextField(labelWithString: "已安装 " + version + "（构建 " + String(build) + "）")
        installed.font = .systemFont(ofSize: 13)
        installed.textColor = .secondaryLabelColor
        let titles = NSStackView(views: [heading, installed])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 3
        let header = NSStackView(views: [icon, titles])
        header.spacing = 12

        status.font = .systemFont(ofSize: 17, weight: .semibold)
        status.setAccessibilityIdentifier("update-status")
        status.lineBreakMode = .byTruncatingTail
        notes.isEditable = false
        notes.isSelectable = true
        notes.isRichText = false
        notes.drawsBackground = false
        notes.textContainerInset = .zero
        notes.textContainer?.lineFragmentPadding = 0
        notes.textContainer?.widthTracksTextView = true
        notes.isHorizontallyResizable = false
        notes.isVerticallyResizable = true
        notes.autoresizingMask = [.width]
        notes.font = .systemFont(ofSize: 13)
        notes.textColor = .secondaryLabelColor
        notes.setAccessibilityLabel("版本说明")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = notes
        scroll.borderType = .noBorder

        progress.style = .bar
        progress.controlSize = .small
        progress.minValue = 0
        progress.maxValue = 1
        progress.isHidden = true
        source.target = self
        source.action = #selector(editChannel)
        source.bezelStyle = .inline
        source.setAccessibilityIdentifier("update-source")
        primary.target = self
        primary.action = #selector(performAction)
        primary.bezelStyle = .rounded
        primary.keyEquivalent = "\r"
        primary.setAccessibilityIdentifier("update-primary")
        for view in [header, status, scroll, progress, source, primary] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            status.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            scroll.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 9),
            scroll.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -10),
            progress.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            progress.bottomAnchor.constraint(equalTo: primary.topAnchor, constant: -14),
            source.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            source.centerYAnchor.constraint(equalTo: primary.centerYAnchor),
            source.trailingAnchor.constraint(lessThanOrEqualTo: primary.leadingAnchor, constant: -12),
            primary.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            primary.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -19)
        ])
        refreshSourceLabel()
    }

    private func refreshSourceLabel() {
        if channel == officialChannel { source.title = "更新源 · 官方发布页…" }
        else { source.title = channel.isFileURL ? "更新源 · 本机发布目录…" : "更新源 · 自定义网址…" }
        source.toolTip = channel.isFileURL ? channel.deletingLastPathComponent().path : channel.absoluteString
    }

    private func display(title: String, detail: String, action: String) {
        status.stringValue = title
        notes.string = detail
        notes.scrollToBeginningOfDocument(nil)
        primary.title = action
        // A background result can arrive while the user presses Return.
        // Installation always requires an explicit action.
        primary.keyEquivalent = busy || release != nil ? "" : "\r"
        primary.isEnabled = !busy
        source.isEnabled = !busy
        window?.standardWindowButton(.closeButton)?.isEnabled = !installing
        progress.isHidden = !busy
        if busy && progress.isIndeterminate { progress.startAnimation(nil) }
        if !busy { progress.stopAnimation(nil) }
    }

    @objc private func performAction() {
        if checkingInBackground { show(); return }
        if let installTask {
            installTask.cancel()
            primary.isEnabled = false
            status.stringValue = "正在暂停…"
            return
        }
        guard !busy else { return }
        if let release, let checkedChannel {
            if needsReview {
                needsReview = false
                display(title: "发现新版本 " + release.version, detail: release.notes, action: "安装并重新打开")
            } else { install(release, from: checkedChannel) }
        } else { check() }
    }

    private func check(inBackground: Bool = false) {
        guard !busy else { return }
        automaticTimer?.invalidate()
        schedule.begin(at: Date())
        busy = true
        checkingInBackground = inBackground
        progress.isIndeterminate = true
        let address = channel
        if !inBackground {
            canResume = false
            release = nil
            checkedChannel = nil
            refreshSourceLabel()
            display(title: "正在检查更新…", detail: "正在读取发布说明并验证签名。", action: "检查中")
        }
        Task { [self] in
            do {
                let latest = try await CaperUpdateFiles.check(channel: address)
                let background = finishCheck(success: true)
                if latest.build > build {
                    onAvailableVersion?(latest.version)
                    let alreadyOpen = window?.isVisible == true
                    if background && release?.build == latest.build && checkedChannel == address &&
                       release?.sha256 == latest.sha256 && release?.archive == latest.archive {
                        return // Preserve a paused download and the previous notes.
                    }
                    canResume = false
                    release = nil
                    checkedChannel = nil
                    // A closed window must not pin the menu to an old offer.
                    // Keep the badge and fetch fresh details on the next click.
                    guard alreadyOpen || (background && lastOfferedBuild != latest.build) else { return }
                    if window == nil { makeWindow() }
                    if !alreadyOpen { window?.orderFrontRegardless() }
                    if window?.isVisible == true { lastOfferedBuild = latest.build }
                    release = latest
                    checkedChannel = address
                    needsReview = background && alreadyOpen
                    display(title: "发现新版本 " + latest.version, detail: detailWithReceipt(latest.notes),
                            action: needsReview ? "查看新版…" : "安装并重新打开")
                } else {
                    canResume = false
                    release = nil
                    checkedChannel = nil
                    lastOfferedBuild = nil
                    onAvailableVersion?(nil)
                    guard !background || window?.isVisible == true else { return }
                    let details = latest.build == build ? latest.notes : "更新源中的版本是 " + latest.version + "。"
                    display(title: latest.build == build ? "已是最新版本" : "已安装更新的版本",
                            detail: detailWithReceipt(details), action: "重新检查")
                }
            } catch {
                let background = finishCheck(success: false)
                guard !background || (window?.isVisible == true && release == nil) else { return }
                let details = error.localizedDescription + "\n\n稍后会自动重试，也可以手动重新检查。"
                display(title: "暂时无法检查更新", detail: detailWithReceipt(details), action: "重新检查")
            }
        }
    }

    private func finishCheck(success: Bool) -> Bool {
        let background = checkingInBackground
        checkingInBackground = false
        busy = false
        schedule.finish(success: success, at: Date())
        armTimer()
        return background
    }

    private func showDownload(_ update: CaperDownloadProgress) {
        guard let installTask, !installTask.isCancelled else { return }
        let mb = Double(update.bytes) / 1_000_000
        let count = String(format: "%.1f 兆", mb)
        var label = update.attempt == 0 ? "正在下载" : "第 \(update.attempt) 次重试"
        var detail = "已下载 " + count
        if let total = update.total {
            let fraction = Double(update.bytes) / Double(total)
            progress.isIndeterminate = false
            progress.doubleValue = fraction
            if update.bytes == total {
                status.stringValue = "下载完成，正在校验和解压…"
                notes.string = detail + "。\n\n校验成功后，键帽大盗会重新打开。"
                primary.isEnabled = false
                primary.title = "正在验证"
                return
            }
            label += "  \(Int(fraction * 100))%"
            detail += String(format: "，共 %.1f 兆", Double(total) / 1_000_000)
        } else {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        }
        primary.isEnabled = true
        primary.title = "暂停下载"
        status.stringValue = label
        if update.bytesPerSecond > 0 {
            detail += update.bytesPerSecond >= 1_000_000
                ? String(format: "，每秒 %.1f 兆", update.bytesPerSecond / 1_000_000)
                : String(format: "，每秒 %.0f 千字节", update.bytesPerSecond / 1000)
        }
        notes.string = detail + "\n\n网络中断时会自动重试。下载并校验成功后，键帽大盗会重新打开。"
    }

    private func install(_ version: CaperRelease, from address: URL) {
        busy = true
        installing = true
        canResume = false
        progress.isIndeterminate = true
        display(title: "准备更新至 " + version.version, detail: "正在取得并校验更新包。完成后应用会重新打开。", action: "正在安装")
        installTask = Task { [self] in
            defer { installTask = nil }
            do {
                let stage = try await CaperUpdateFiles.stage(version, channel: address) { [weak self] update in
                    Task { @MainActor in self?.showDownload(update) }
                }
                let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/CaperUpdateInstaller")
                let process = Process()
                process.executableURL = helper
                process.arguments = [stage.path, String(ProcessInfo.processInfo.processIdentifier), String(build), String(version.build)]
                do { try Task.checkCancellation(); try process.run() }
                catch { try? FileManager.default.removeItem(at: stage); throw error }
                NSApplication.shared.terminate(nil)
            } catch {
                busy = false
                installing = false
                if Task.isCancelled {
                    canResume = true
                    display(title: "已暂停下载", detail: "点「继续下载」可以接着下载这个版本。", action: "继续下载")
                    return
                }
                if error is URLError {
                    canResume = true
                    display(title: "网络连接中断", detail: error.localizedDescription + "\n\n已收到的部分会保留，网络恢复后可以重试。", action: "重试下载")
                    return
                }
                release = nil
                checkedChannel = nil
                display(title: "更新未安装", detail: error.localizedDescription, action: "重新检查")
            }
        }
    }

    @objc private func editChannel() {
        guard !busy, let window else { return }
        let alert = NSAlert()
        alert.messageText = "选择更新来源"
        alert.informativeText = "留空使用键帽大盗的官方发布页，也可以指定其他更新清单或使用本机目录。"
        let address = NSTextField(string: channel == officialChannel || channel.isFileURL ? "" : channel.absoluteString)
        address.placeholderString = "https://…/latest.json"
        address.frame = NSRect(x: 0, y: 0, width: 330, height: 25)
        address.setAccessibilityLabel("网络更新清单网址")
        alert.accessoryView = address
        alert.addButton(withTitle: "保存并检查")
        alert.addButton(withTitle: "使用本机目录")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
            let text = address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if response == .alertSecondButtonReturn {
                UserDefaults.standard.set("local", forKey: self.sourceKey)
            } else if text.isEmpty {
                UserDefaults.standard.removeObject(forKey: self.sourceKey)
            } else if let url = CaperRelease.remoteURL(text) {
                UserDefaults.standard.set(url.absoluteString, forKey: self.sourceKey)
            } else {
                self.canResume = false
                self.release = nil
                self.checkedChannel = nil
                self.display(title: "更新地址无效", detail: "请使用以 https:// 开头、指向更新清单的完整网址。", action: "重新检查")
                return
            }
            self.lastOfferedBuild = nil
            self.onAvailableVersion?(nil)
            self.check()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !installing }
    func windowWillClose(_ notification: Notification) {
        if !canResume {
            release = nil
            checkedChannel = nil
        }
    }
}
