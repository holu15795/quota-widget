import Foundation

public enum UsageLevel: Sendable { case normal, warning, critical }

public func level(for usedPercent: Double) -> UsageLevel {
    switch usedPercent {
    case 90...: .critical
    case 70...: .warning
    default: .normal
    }
}

public func countdown(to date: Date?, language: Language, now: Date) -> String {
    guard let date else { return "" }
    guard date.timeIntervalSince(now) >= 1 else { return language.text(vi: "chờ số mới", en: "updating") }
    let left = duration(until: date, language: language, now: now)
    return language.text(vi: "còn \(left)", en: "\(left) left")
}

/// Khoảng thời gian viết gọn, ví dụ "3g05" hoặc "3h 05m".
func duration(until date: Date, language: Language, now: Date) -> String {
    let seconds = Int(date.timeIntervalSince(now))
    let days = seconds / 86400
    if days > 0 { return language.text(vi: "\(days) ngày", en: "\(days)d") }
    let minutes = max(1, seconds / 60)
    if minutes < 60 { return language.text(vi: "\(minutes)p", en: "\(minutes)m") }
    let rest = String(format: "%02d", minutes % 60)
    return language.text(vi: "\(minutes / 60)g\(rest)", en: "\(minutes / 60)h \(rest)m")
}

public func windowName(minutes: Int, language: Language) -> String {
    switch minutes {
    case 10080: language.text(vi: "tuần", en: "weekly")
    case 43200: language.text(vi: "tháng", en: "monthly")
    case let m where m % 1440 == 0: language.text(vi: "\(m / 1440) ngày", en: "\(m / 1440)-day")
    case let m where m % 60 == 0: language.text(vi: "\(m / 60) giờ", en: "\(m / 60)-hour")
    default: language.text(vi: "\(minutes) phút", en: "\(minutes)-minute")
    }
}

public func issueText(_ issue: ProviderIssue, language: Language) -> String {
    switch issue {
    case .notInstalled: language.text(vi: "chưa cài", en: "not installed")
    case .notSignedIn: language.text(vi: "chưa đăng nhập", en: "not signed in")
    case .unreadable: language.text(vi: "không đọc được", en: "can't read")
    case .timedOut: language.text(vi: "quá thời gian", en: "timed out")
    case .offline: language.text(vi: "mất mạng", en: "offline")
    }
}

/// Khung giờ được hiện số to: khung ngắn nhất, trừ khi khung khác đã vào mức cảnh báo và căng hơn.
public func headline(_ windows: [QuotaWindow]) -> QuotaWindow? {
    guard let first = windows.first, let tightest = windows.max(by: { $0.usedPercent < $1.usedPercent }) else { return nil }
    return level(for: tightest.usedPercent) != .normal && tightest.usedPercent > first.usedPercent ? tightest : first
}
