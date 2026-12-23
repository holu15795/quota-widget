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

    /// Số không còn chắc là đúng: lần hỏi gần nhất lỗi, đã quá giờ hồi, hoặc quá 15 phút chưa có số mới.
    public func isStale(now: Date) -> Bool {
        guard issue == nil, let fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) > 900 || windows.contains { $0.resetsAt.map { $0 <= now } ?? false }
    }
}

/// Lần mới thành công thì thay số; lỗi thì giữ số cũ và ghi lý do.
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
