import Foundation
import Testing
@testable import QuotaCore

private let now = Date(timeIntervalSince1970: 1_000_000)
private let window = QuotaWindow(minutes: 300, usedPercent: 19, resetsAt: now.addingTimeInterval(3600))
private let fresh = ProviderReading(id: .claude, windows: [window], fetchedAt: now, issue: nil)

@Test func failureKeepsOldNumbersButMarksThemStale() {
    let later = now.addingTimeInterval(300)
    let merged = merge(fresh, with: .failure(.timedOut), now: later)
    #expect(merged.windows == [window])
    #expect(merged.fetchedAt == now)
    #expect(merged.issue == .timedOut)
    #expect(merged.isStale(now: later))
}

@Test func successClearsIssue() {
    let failed = merge(fresh, with: .failure(.offline), now: now)
    let merged = merge(failed, with: .success([window]), now: now.addingTimeInterval(300))
    #expect(merged.issue == nil)
    #expect(merged.fetchedAt == now.addingTimeInterval(300))
    #expect(!merged.isStale(now: now.addingTimeInterval(300)))
}

@Test func numbersAreStaleAfterReset() {
    let soon = ProviderReading(
        id: .claude, windows: [QuotaWindow(minutes: 300, usedPercent: 19, resetsAt: now.addingTimeInterval(60))], fetchedAt: now)
    #expect(!soon.isStale(now: now.addingTimeInterval(59)))
    #expect(soon.isStale(now: now.addingTimeInterval(61)))
}

@Test func numbersAreStaleWhenRefreshStopped() {
    let long = ProviderReading(id: .codex, windows: [QuotaWindow(minutes: 43200, usedPercent: 1, resetsAt: nil)], fetchedAt: now, issue: nil)
    #expect(!long.isStale(now: now.addingTimeInterval(600)))
    #expect(long.isStale(now: now.addingTimeInterval(1000)))
}

@Test(arguments: [(0, UsageLevel.normal), (69.9, .normal), (70, .warning), (89.9, .warning), (90, .critical), (120, .critical)])
func levels(percent: Double, expected: UsageLevel) { #expect(level(for: percent) == expected) }

@Test(arguments: [
    (3 * 3600 + 50 * 60, "còn 3g50"), (2 * 3600 + 5 * 60, "còn 2g05"), (45 * 60, "còn 45p"), (20, "còn 1p"),
    (6 * 86400 + 3 * 3600, "còn 6 ngày"), (86400, "còn 1 ngày"), (86399, "còn 23g59"), (0, "chờ số mới"), (-5, "chờ số mới"),
])
func countdowns(seconds: Int, text: String) {
    #expect(countdown(to: now.addingTimeInterval(Double(seconds)), language: .vi, now: now) == text)
}

@Test func countdownWithoutDateIsEmpty() { #expect(countdown(to: nil, language: .vi, now: now) == "") }

@Test func issueTexts() {
    #expect(issueText(.notInstalled, language: .vi) == "chưa cài")
    #expect(issueText(.notSignedIn, language: .vi) == "chưa đăng nhập")
    #expect(issueText(.unreadable, language: .vi) == "không đọc được")
    #expect(issueText(.timedOut, language: .vi) == "quá thời gian")
    #expect(issueText(.offline, language: .vi) == "mất mạng")
}

private func used(_ percents: Double...) -> [QuotaWindow] {
    zip([300, 10080], percents).map { QuotaWindow(minutes: $0, usedPercent: $1, resetsAt: nil) }
}

@Test func headlineIsTheShortWindow() {
    #expect(headline(used(27, 19))?.minutes == 300)
    #expect(headline(used(15, 69))?.minutes == 300)
}

@Test func headlineSwitchesWhenTheWeekIsTighter() {
    #expect(headline(used(15, 70))?.minutes == 10080)
    #expect(headline(used(94, 72))?.minutes == 300)
    #expect(headline(used(80, 95))?.minutes == 10080)
}

@Test func headlineOfNothingIsNil() { #expect(headline([]) == nil) }

// MARK: Languages

@Test(arguments: [
    (3 * 3600 + 50 * 60, "3h 50m left"), (2 * 3600 + 5 * 60, "2h 05m left"), (45 * 60, "45m left"), (20, "1m left"),
    (6 * 86400 + 3 * 3600, "6d left"), (86400, "1d left"), (0, "updating"),
])
func countdownsInEnglish(seconds: Int, text: String) {
    #expect(countdown(to: now.addingTimeInterval(Double(seconds)), language: .en, now: now) == text)
}

@Test(arguments: [
    (300, "5 giờ", "5-hour"), (10080, "tuần", "weekly"), (43200, "tháng", "monthly"), (1440, "1 ngày", "1-day"), (90, "90 phút", "90-minute"),
])
func windowNames(minutes: Int, vi: String, en: String) {
    #expect(windowName(minutes: minutes, language: .vi) == vi)
    #expect(windowName(minutes: minutes, language: .en) == en)
}

@Test func issueTextsInEnglish() {
    let all: [ProviderIssue] = [.notInstalled, .notSignedIn, .unreadable, .timedOut, .offline]
    #expect(all.map { issueText($0, language: .en) } == ["not installed", "not signed in", "can't read", "timed out", "offline"])
}

@Test func languageFollowsTheFirstSystemLanguage() {
    #expect(Language(preferred: ["vi-VN", "en-US"]) == .vi)
    #expect(Language(preferred: ["en-VN", "vi-VN"]) == .en)
    #expect(Language(preferred: ["fr-FR"]) == .en)
    #expect(Language(preferred: []) == .en)
}
