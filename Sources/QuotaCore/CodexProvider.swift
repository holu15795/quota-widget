import Foundation

public protocol QuotaProvider: Sendable {
    var id: ProviderID { get }
    /// Asks the vendor's tool. Errors are always a `ProviderIssue`.
    func fetch() async throws -> [QuotaWindow]
}

public struct CodexProvider: QuotaProvider {
    public let id = ProviderID.codex
    let locator: ToolLocator

    public init(locator: ToolLocator = .system) { self.locator = locator }

    public func fetch() async throws -> [QuotaWindow] {
        guard let tool = locator.locate(id) else { throw ProviderIssue.notInstalled }
        let reply = try await ToolRunner().converse(
            tool, ["app-server"],
            steps: [
                (#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"quota-widget","version":"1.1.0"}}}"#, 1),
                (#"{"method":"initialized"}"#, nil),
                (#"{"id":2,"method":"account/rateLimits/read"}"#, nil),
            ],
            finalID: 2, timeout: .seconds(20))
        return try CodexParser.parse(reply)
    }
}

public enum CodexParser {
    private struct Reply: Decodable {
        struct Failure: Decodable { var message: String }
        struct Result: Decodable { var rateLimits: Limits? }
        struct Limits: Decodable { var primary: Window?; var secondary: Window? }
        struct Window: Decodable { var usedPercent: Double?; var windowDurationMins: Int?; var resetsAt: Double? }
        var error: Failure?
        var result: Result?
    }

    public static func parse(_ data: Data) throws -> [QuotaWindow] {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ProviderIssue.unreadable }
        if let error = reply.error {
            throw error.message.localizedCaseInsensitiveContains("authentication") ? ProviderIssue.notSignedIn : .unreadable
        }
        let windows = [reply.result?.rateLimits?.primary, reply.result?.rateLimits?.secondary].compactMap { window -> QuotaWindow? in
            guard let used = window?.usedPercent, let minutes = window?.windowDurationMins else { return nil }
            return QuotaWindow(
                minutes: minutes, usedPercent: used,
                resetsAt: window?.resetsAt.map(Date.init(timeIntervalSince1970:)))
        }
        guard !windows.isEmpty else { throw ProviderIssue.unreadable }
        return windows.sorted { $0.minutes < $1.minutes }
    }
}
