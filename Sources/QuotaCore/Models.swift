import Foundation

public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case claude, codex, antigravity
}

/// Một khung giờ quota, dài `minutes` phút (300 là 5 giờ, 10080 là tuần). `usedPercent` là phần đã dùng.
public struct QuotaWindow: Codable, Equatable, Sendable {
    public var minutes: Int
    public var usedPercent: Double
    public var resetsAt: Date?

    public init(minutes: Int, usedPercent: Double, resetsAt: Date?) {
        self.minutes = minutes
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }
}

public enum ProviderIssue: String, Error, Codable, Sendable {
    case notInstalled, notSignedIn, unreadable, timedOut, offline
}

/// Chặn số không thể có thật, để widget không bao giờ hiện hay lưu chúng.
/// Vượt 100% một chút là có thật ở vài gói; âm rất nhỏ là do làm tròn.
public func checked(_ windows: [QuotaWindow]) throws -> [QuotaWindow] {
    try windows.map { window in
        guard window.usedPercent > -0.5, window.usedPercent <= 1000 else { throw ProviderIssue.unreadable }
        var window = window
        window.usedPercent = max(0, window.usedPercent)
        return window
    }
}
