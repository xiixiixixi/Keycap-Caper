import AppKit

/// Keep the previous mute preference independent of the chosen listening level.
final class SoundVolume {
    private let defaults: UserDefaults
    private static let levelKey = "typingVolumePercent"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var muted: Bool {
        get { defaults.bool(forKey: "muted") }
        set { defaults.set(newValue, forKey: "muted") }
    }

    var percent: Int {
        get { min(100, max(0, defaults.object(forKey: Self.levelKey) as? Int ?? 100)) }
        set { defaults.set(min(100, max(0, newValue)), forKey: Self.levelKey) }
    }

    func gain(for tap: Float) -> Float {
        guard !muted, tap.isFinite, tap > 0 else { return 0 }
        return min(1, tap) * (Float(percent) / 100)
    }
}

/// Both menus have their own native slider but share one preference.
final class SoundVolumeView: NSView {
    private let volume: SoundVolume
    private let didChange: () -> Void
    private let title = NSTextField(labelWithString: "打字音量")
    private let value = NSTextField(labelWithString: "")
    private let slider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)

    init(volume: SoundVolume, didChange: @escaping () -> Void) {
        self.volume = volume
        self.didChange = didChange
        super.init(frame: NSRect(x: 0, y: 0, width: 264, height: 32))
        autoresizingMask = [.width]
        title.frame = NSRect(x: 23, y: 7, width: 60, height: 18)
        value.frame = NSRect(x: 207, y: 7, width: 43, height: 18)
        value.autoresizingMask = [.minXMargin]
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        slider.frame = NSRect(x: 85, y: 4, width: 118, height: 24)
        slider.autoresizingMask = [.width]
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(slide)
        slider.setAccessibilityLabel("打字音量")
        addSubview(title)
        addSubview(slider)
        addSubview(value)
        refresh()
    }

    required init?(coder: NSCoder) { return nil }

    func refresh() {
        slider.integerValue = volume.percent
        title.textColor = volume.muted ? .secondaryLabelColor : .labelColor
        slider.toolTip = volume.muted ? "已静音。打开「打字时播放音效」后生效。" : "只调整桌宠音效，停下时试听一声。"
        updateValue()
    }

    private func updateValue() {
        value.stringValue = "\(volume.percent)%"
        slider.setAccessibilityValueDescription(value.stringValue)
    }

    @objc private func slide() {
        let level = Int(slider.doubleValue.rounded())
        guard level != volume.percent else { return }
        volume.percent = level
        updateValue()
        didChange()
    }
}
