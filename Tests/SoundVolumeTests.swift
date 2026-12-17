import AppKit

// Link with Sources/SoundVolume.swift. The test never plays audio or shows a window.
@main
struct SoundVolumeTests {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let suite = "org.keycapcaper.volume-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let volume = SoundVolume(defaults: defaults)
        precondition(volume.percent == 100 && volume.gain(for: 1) == 1)
        precondition(volume.gain(for: 0.49) == 0.49)
        precondition(volume.gain(for: 2) == 1 && volume.gain(for: -1) == 0)
        precondition(volume.gain(for: .nan) == 0 && volume.gain(for: .infinity) == 0)
        volume.percent = -1
        precondition(volume.percent == 0 && volume.gain(for: 1) == 0)
        volume.percent = 101
        precondition(volume.percent == 100)

        // Preferences saved by old installations must still suppress all sound.
        defaults.set(true, forKey: "muted")
        precondition(volume.muted && volume.gain(for: 1) == 0)
        var changes = 0
        let menuBar = SoundVolumeView(volume: volume) { changes += 1 }
        let context = SoundVolumeView(volume: volume) { changes += 1 }
        func slider(in row: SoundVolumeView) -> NSSlider {
            row.subviews.compactMap { $0 as? NSSlider }.first!
        }
        func set(_ row: SoundVolumeView, _ value: Double, expected: Int) {
            let control = slider(in: row)
            precondition(control.isContinuous && control.isEnabled)
            control.doubleValue = value
            precondition(control.sendAction(control.action, to: control.target))
            precondition(volume.percent == expected)
            let labels = row.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
            precondition(labels.contains("\(expected)%"))
        }
        set(menuBar, 39.6, expected: 40)
        set(menuBar, 40.3, expected: 40)
        precondition(changes == 1 && volume.muted && volume.gain(for: 0.66) == 0)
        volume.muted = false
        context.refresh()
        precondition(slider(in: context).integerValue == 40)
        precondition(volume.gain(for: 1) == 0.4 && volume.gain(for: 0.5) == 0.2)
        set(context, 0, expected: 0)
        precondition(volume.gain(for: 1) == 0 && !volume.muted)
        precondition(SoundVolume(defaults: UserDefaults(suiteName: suite)!).percent == 0)
        set(context, 72, expected: 72)
        menuBar.refresh()
        precondition(changes == 3 && slider(in: menuBar).integerValue == 72)
        volume.muted = true
        let restored = SoundVolume(defaults: UserDefaults(suiteName: suite)!)
        precondition(restored.muted && restored.percent == 72 && restored.gain(for: 1) == 0)
        restored.muted = false
        precondition(restored.gain(for: 1) == 0.72)
        print("Volume defaults, mute, both slider actions, percentages, persistence and rhythm gain passed.")
    }
}
