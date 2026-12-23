import Foundation

public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case claude, codex, antigravity
}

/// One quota limit lasting `minutes` minutes (300 is 5 hours, 10080 is a week). `usedPercent` is the part already used.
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

/// Rejects impossible numbers, so the widget never shows or saves them.
/// Slightly over 100% is real on some plans; a tiny negative is a rounding error.
public func checked(_ windows: [QuotaWindow]) throws -> [QuotaWindow] {
    try windows.map { window in
        guard window.usedPercent > -0.5, window.usedPercent <= 1000 else { throw ProviderIssue.unreadable }
        var window = window
        window.usedPercent = max(0, window.usedPercent)
        return window
    }
}
