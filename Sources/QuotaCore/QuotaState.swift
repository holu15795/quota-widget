import Foundation

public struct ProviderReading: Codable, Equatable, Sendable {
    public var id: ProviderID
    public var windows: [QuotaWindow]
    public var fetchedAt: Date?
    public var issue: ProviderIssue?

    public init(id: ProviderID, windows: [QuotaWindow] = [], fetchedAt: Date? = nil, issue: ProviderIssue? = nil) {
        self.id = id
        self.windows = windows
        self.fetchedAt = fetchedAt
        self.issue = issue
    }

    /// The number may be wrong: the last refresh failed, the reset time has passed, or it is over 15 minutes old.
    public func isStale(now: Date) -> Bool {
        guard issue == nil, let fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) > 900 || windows.contains { $0.resetsAt.map { $0 <= now } ?? false }
    }
}

/// A success replaces the numbers; a failure keeps the old ones and records why.
public func merge(_ old: ProviderReading, with result: Result<[QuotaWindow], ProviderIssue>, now: Date) -> ProviderReading {
    switch result {
    case .success(let windows):
        return ProviderReading(id: old.id, windows: windows, fetchedAt: now)
    case .failure(let issue):
        var reading = old
        reading.issue = issue
        return reading
    }
}
