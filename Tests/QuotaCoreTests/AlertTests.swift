import Foundation
import Testing
@testable import QuotaCore

private let now = Date(timeIntervalSince1970: 1_000_000)
private func short(_ used: Double) -> QuotaWindow { QuotaWindow(minutes: 300, usedPercent: used, resetsAt: now.addingTimeInterval(4980)) }
private func week(_ used: Double) -> QuotaWindow { QuotaWindow(minutes: 10080, usedPercent: used, resetsAt: now.addingTimeInterval(200_000)) }

@Test func alertsOnceWhenReachingNinety() {
    var tracker = AlertTracker()
    #expect(tracker.update(.claude, [short(89.9)]) == [])
    #expect(tracker.update(.claude, [short(90)]) == [.nearlyOut(.claude, short(90))])
    #expect(tracker.update(.claude, [short(95)]) == [])
    #expect(tracker.update(.claude, [short(100)]) == [])
}

@Test func hoveringAroundNinetyDoesNotRepeat() {
    var tracker = AlertTracker()
    _ = tracker.update(.antigravity, [short(91)])
    #expect(tracker.update(.antigravity, [short(88)]) == [])
    #expect(tracker.update(.antigravity, [short(91)]) == [])
}

@Test func reportsRecoveryThenCanAlertAgain() {
    var tracker = AlertTracker()
    _ = tracker.update(.claude, [short(97)])
    #expect(tracker.update(.claude, [short(2)]) == [.recovered(.claude, short(2))])
    #expect(tracker.update(.claude, [short(3)]) == [])
    #expect(tracker.update(.claude, [short(92)]) == [.nearlyOut(.claude, short(92))])
}

@Test func windowsAndAgentsAreIndependent() {
    var tracker = AlertTracker()
    #expect(tracker.update(.claude, [short(95), week(50)]) == [.nearlyOut(.claude, short(95))])
    #expect(tracker.update(.claude, [short(95), week(93)]) == [.nearlyOut(.claude, week(93))])
    #expect(tracker.update(.antigravity, [short(95)]) == [.nearlyOut(.antigravity, short(95))])
}

@Test func restartDoesNotRepeatAlert() throws {
    var tracker = AlertTracker()
    _ = tracker.update(.claude, [short(95)])
    var restored = try JSONDecoder().decode(AlertTracker.self, from: JSONEncoder().encode(tracker))
    #expect(restored.update(.claude, [short(96)]) == [])
}

@Test func alertTexts() {
    let near = alertText(.nearlyOut(.claude, short(93)), name: "Claude", language: .vi, now: now)
    #expect(near.title == "Claude sắp hết quota")
    #expect(near.body == "Khung 5 giờ đã dùng 93%, còn 1g23 nữa mới hồi.")
    let out = alertText(.nearlyOut(.claude, short(100)), name: "Claude", language: .vi, now: now)
    #expect(out.title == "Claude đã hết quota")
    let unknown = alertText(.nearlyOut(.claude, QuotaWindow(minutes: 10080, usedPercent: 91, resetsAt: nil)), name: "Claude", language: .vi, now: now)
    #expect(unknown.body == "Khung tuần đã dùng 91%.")
    let back = alertText(.recovered(.claude, short(2)), name: "Claude", language: .vi, now: now)
    #expect(back.title == "Claude có quota lại rồi")
    #expect(back.body == "Khung 5 giờ đã hồi, mới dùng 2%.")
}

@Test func alertTextsInEnglish() {
    let near = alertText(.nearlyOut(.claude, short(93)), name: "Claude", language: .en, now: now)
    #expect(near.title == "Claude is almost out of quota")
    #expect(near.body == "The 5-hour limit is 93% used. Resets in 1h 23m.")
    let out = alertText(.nearlyOut(.claude, QuotaWindow(minutes: 10080, usedPercent: 100, resetsAt: nil)), name: "Claude", language: .en, now: now)
    #expect(out.title == "Claude is out of quota")
    #expect(out.body == "The weekly limit is 100% used.")
    let back = alertText(.recovered(.claude, short(2)), name: "Claude", language: .en, now: now)
    #expect(back.title == "Claude quota is back")
    #expect(back.body == "The 5-hour limit has reset: 2% used so far.")
}

@Test func newWindowAlertsAgainEvenIfTheResetWasNeverSeen() {
    var tracker = AlertTracker()
    let later = QuotaWindow(minutes: 300, usedPercent: 96, resetsAt: now.addingTimeInterval(4980 + 5 * 3600))
    _ = tracker.update(.claude, [short(95)])
    #expect(tracker.update(.claude, [later]) == [.nearlyOut(.claude, later)])
    #expect(tracker.update(.claude, [later]) == [])
}

@Test func smallResetTimeDriftDoesNotRepeat() {
    var tracker = AlertTracker()
    _ = tracker.update(.claude, [short(95)])
    #expect(tracker.update(.claude, [QuotaWindow(minutes: 300, usedPercent: 96, resetsAt: now.addingTimeInterval(5100))]) == [])
    #expect(tracker.update(.claude, [QuotaWindow(minutes: 300, usedPercent: 96, resetsAt: nil)]) == [])
}
