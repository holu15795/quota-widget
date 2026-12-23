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

    /// `data` gồm cả lời báo lỗi của công cụ; dữ liệu nằm trên dòng bắt đầu bằng `{`.
    /// Google trả về phần còn lại; đổi sang phần đã dùng. Chỉ lấy nhóm model Gemini.
    public static func parse(_ data: Data) throws -> [QuotaWindow] {
        let text = String(decoding: data, as: UTF8.self)
        guard let json = text.split(separator: "\n").first(where: { $0.hasPrefix("{") }) else {
            throw text.localizedCaseInsensitiveContains("sign in") ? ProviderIssue.notSignedIn : .unreadable
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(json.utf8)),
            let gemini = reply.command.data.groups.first(where: { $0.name.hasPrefix("Gemini") })
        else { throw ProviderIssue.unreadable }
        let windows = [("5h", 300), ("weekly", 10080)].compactMap { key, minutes -> QuotaWindow? in
            guard let bucket = gemini.buckets.first(where: { $0.window == key }), let remaining = bucket.remaining_fraction
            else { return nil }
            return QuotaWindow(
                minutes: minutes, usedPercent: (1 - remaining) * 100,
                resetsAt: bucket.reset_time.flatMap { ISO8601DateFormatter().date(from: $0) })
        }
        guard !windows.isEmpty else { throw ProviderIssue.unreadable }
        return windows
    }
}
