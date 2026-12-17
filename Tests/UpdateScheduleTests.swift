import Foundation

@main
struct UpdateScheduleTests {
    static func main() {
        var plan = UpdateSchedule()
        let zero = Date(timeIntervalSince1970: 100_000)
        func at(_ seconds: Double) -> Date { zero.addingTimeInterval(seconds) }

        // Starting the monitor also delivers an initial path, not a reconnect.
        plan.begin(at: zero)
        plan.connectionChanged(online: true, at: at(0.1))
        precondition(plan.next == nil)
        plan.finish(success: true, at: at(1))
        precondition(plan.next == at(901))
        plan.wake(at: at(100))
        plan.wake(at: at(101))
        precondition(plan.next == at(105))
        plan.begin(at: at(105))
        plan.finish(success: false, at: at(110))
        precondition(plan.next == at(170))
        plan.connectionChanged(online: false, at: at(113))
        plan.connectionChanged(online: true, at: at(140))
        precondition(plan.next == at(145))
        plan.begin(at: at(145))
        plan.finish(success: false, at: at(150))
        precondition(plan.next == at(450))
        plan.begin(at: at(450))
        plan.finish(success: false, at: at(451))
        precondition(plan.next == at(1351))

        // A connection restored while an existing request is outstanding
        // gets one follow-up only if that request actually failed.
        plan.begin(at: at(1351))
        plan.connectionChanged(online: false, at: at(1352))
        plan.connectionChanged(online: true, at: at(1353))
        plan.finish(success: false, at: at(1354))
        precondition(plan.next == at(1381))
        plan.begin(at: at(1381))
        plan.wake(at: at(1382))
        plan.finish(success: true, at: at(1383))
        precondition(plan.next == at(2283))
        plan.begin(at: at(2283))
        plan.finish(success: false, at: at(2284))
        precondition(plan.next == at(2344))
        plan.postpone(at: at(2344))
        precondition(plan.next == at(2404))
        print("PASS regular checks, offline retries, wake, recovery, event merging and reset")
    }
}
