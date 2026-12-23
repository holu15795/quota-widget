import Foundation

public struct AntigravityProvider: QuotaProvider {
    public let id = ProviderID.antigravity
    let locator: ToolLocator

    public init(locator: ToolLocator = .system) { self.locator = locator }

    public func fetch() async throws -> [QuotaWindow] {
        guard let tool = locator.locate(id) else { throw ProviderIssue.notInstalled }
        let reply = try await ToolRunner(extraEnvironment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"])
            .run(tool, ["--log-file", "/dev/null", "usage", "--json"], timeout: .seconds(90), includeErrors: true)
        return try AntigravityParser.parse(reply)
    }
}

public enum AntigravityParser {
    private struct Reply: Decodable {
        struct Command: Decodable { var data: Payload }
        struct Payload: Decodable { var groups: [Group] }
        struct Group: Decodable { var name: String; var buckets: [Bucket] }
        struct Bucket: Decodable { var window: String?; var remaining_fraction: Double?; var reset_time: String? }
        var command: Command
    }

    /// `data` includes the tool's error text; the reply is on one line that starts with `{`.
    /// Google reports what is left; this converts it to what is used. Only the Gemini model group is read.
    public static func parse(_ data: Data) throws -> [QuotaWindow] {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(separator: "\n").filter { $0.hasPrefix("{") }
        guard !lines.isEmpty else {
            throw text.localizedCaseInsensitiveContains("sign in") ? ProviderIssue.notSignedIn : .unreadable
        }
        guard let reply = lines.lazy.compactMap({ try? JSONDecoder().decode(Reply.self, from: Data($0.utf8)) }).first,
            let gemini = reply.command.data.groups.first(where: { $0.name.hasPrefix("Gemini") })
        else { throw ProviderIssue.unreadable }
        let windows = try [("5h", 300), ("weekly", 10080)].compactMap { key, minutes -> QuotaWindow? in
            guard let bucket = gemini.buckets.first(where: { $0.window == key }) else { return nil }
            // A limit without a number is not guessed at: it may mean nothing is left.
            guard let remaining = bucket.remaining_fraction else { throw ProviderIssue.unreadable }
            return QuotaWindow(minutes: minutes, usedPercent: (1 - remaining) * 100, resetsAt: bucket.reset_time.flatMap(date))
        }
        guard !windows.isEmpty else { throw ProviderIssue.unreadable }
        return windows
    }

    private static func date(_ text: String) -> Date? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions.insert(.withFractionalSeconds)
        return ISO8601DateFormatter().date(from: text) ?? precise.date(from: text)
    }
}
