import Foundation

/// One deadline for periodic checks, network recovery and waking from sleep.
struct UpdateSchedule {
    private(set) var next: Date?
    private var lastStart: Date?
    private var failures = 0
    private var online: Bool?

    mutating func begin(at now: Date) {
        next = nil
        lastStart = now
    }

    mutating func finish(success: Bool, at now: Date) {
        if success {
            failures = 0
            next = now.addingTimeInterval(15 * 60)
        } else {
            failures = min(3, failures + 1)
            let minutes: TimeInterval = failures == 1 ? 1 : failures == 2 ? 5 : 15
            scheduleEarlier(now.addingTimeInterval(minutes * 60))
        }
    }

    mutating func connectionChanged(online: Bool, at now: Date) {
        if self.online == false && online { wake(at: now) }
        self.online = online
    }

    mutating func postpone(at now: Date) {
        next = now.addingTimeInterval(60)
    }

    mutating func wake(at now: Date) {
        // Give networking a moment to settle. Several wake or path events
        // in quick succession must not postpone the first scheduled check.
        var target = now.addingTimeInterval(5)
        if let lastStart, lastStart <= now {
            target = max(target, lastStart.addingTimeInterval(30))
        }
        scheduleEarlier(target)
    }

    private mutating func scheduleEarlier(_ target: Date) {
        next = min(next ?? target, target)
    }
}
