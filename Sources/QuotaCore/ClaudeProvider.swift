import Foundation

public struct ClaudeProvider: QuotaProvider {
    public let id = ProviderID.claude
    let locator: ToolLocator

    public init(locator: ToolLocator = .system) { self.locator = locator }

    public func fetch() async throws -> [QuotaWindow] {
        guard let tool = locator.locate(id) else { throw ProviderIssue.notInstalled }
        // No saved session and no plugins, so asking leaves no files in ~/.claude/projects.
        let reply = try await ToolRunner().run(
            tool,
            ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config"],
            timeout: .seconds(30))
        return try ClaudeParser.parse(reply, now: Date(), timeZone: .current)
    }
}

/// Claude Code answers in English prose, with no structured data. The lines to read look like:
/// `Current session: 21% used · 1h 28m of 5h · resets Dec 23 at 1:20pm (Asia/Saigon)`
public enum ClaudeParser {
    private struct Reply: Decodable { var result: String? }

    public static func parse(_ data: Data, now: Date, timeZone: TimeZone) throws -> [QuotaWindow] {
        guard let text = (try? JSONDecoder().decode(Reply.self, from: data))?.result else { throw ProviderIssue.unreadable }
        let names = [("Current session:", 300), ("Current week (all models):", 10080)]
        let windows = names.compactMap { prefix, minutes -> QuotaWindow? in
            guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(prefix) }),
                let match = line.firstMatch(of: /(\d+(?:\.\d+)?)% used/), let used = Double(match.1)
            else { return nil }
            return QuotaWindow(minutes: minutes, usedPercent: used, resetsAt: resetDate(in: line, now: now, timeZone: timeZone))
        }
        // A weekly number without a session number means the wording changed; showing it alone would look like plenty is left.
        if let first = windows.first {
            guard first.minutes == 300 else { throw ProviderIssue.unreadable }
            return windows
        }
        // When signed out, the command only prints the cost of the session.
        throw text.contains("Estimated cost:") ? ProviderIssue.notSignedIn : .unreadable
    }

    private static func resetDate(in line: Substring, now: Date, timeZone: TimeZone) -> Date? {
        guard let match = line.firstMatch(of: /resets ([A-Z][a-z]{2}) (\d{1,2}) at (\d{1,2})(?::(\d{2}))?(am|pm)(?: \(([^)]+)\))?/),
            let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(match.1)),
            let day = Int(match.2), let hour = Int(match.3)
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = match.6.flatMap { TimeZone(identifier: String($0)) } ?? timeZone
        let year = calendar.component(.year, from: now)
        // The text has no year: pick the one that lands closest to now.
        return [year - 1, year, year + 1].compactMap { year in
            calendar.date(from: DateComponents(
                year: year, month: month + 1, day: day,
                hour: hour % 12 + (match.5 == "pm" ? 12 : 0), minute: match.4.flatMap { Int($0) } ?? 0))
        }.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }
}
