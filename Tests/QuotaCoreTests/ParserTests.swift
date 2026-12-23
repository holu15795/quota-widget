import Foundation
import Testing
@testable import QuotaCore

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}
private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private let now = date("2026-12-23T02:49:00Z")
private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

private func claude(_ text: String, now: Date = now, zone: TimeZone = saigon) throws -> [QuotaWindow] {
    try ClaudeParser.parse(JSONSerialization.data(withJSONObject: ["result": text]), now: now, timeZone: zone)
}
private func codex(_ limits: String) throws -> [QuotaWindow] {
    try CodexParser.parse(Data("{\"id\":2,\"result\":{\"rateLimits\":\(limits)}}".utf8))
}
private func antigravity(_ groups: String) throws -> [QuotaWindow] {
    try AntigravityParser.parse(Data("{\"command\":{\"name\":\"usage\",\"data\":{\"groups\":\(groups)}}}".utf8))
}

// MARK: Codex

@Test func codexFixture() throws {
    #expect(try CodexParser.parse(fixture("codex")) == [
        QuotaWindow(minutes: 43200, usedPercent: 0, resetsAt: Date(timeIntervalSince1970: 1_800_584_986))
    ])
}

@Test(arguments: [300, 10080, 43200, 1440, 90])
func codexKeepsWindowLength(minutes: Int) throws {
    let windows = try codex("{\"primary\":{\"usedPercent\":12.5,\"windowDurationMins\":\(minutes),\"resetsAt\":1}}")
    #expect(windows.map(\.minutes) == [minutes])
}

@Test func codexKeepsBothWindows() throws {
    let windows = try codex("""
    {"primary":{"usedPercent":40,"windowDurationMins":300,"resetsAt":100},"secondary":{"usedPercent":8,"windowDurationMins":10080,"resetsAt":null}}
    """)
    #expect(windows == [
        QuotaWindow(minutes: 300, usedPercent: 40, resetsAt: Date(timeIntervalSince1970: 100)),
        QuotaWindow(minutes: 10080, usedPercent: 8, resetsAt: nil),
    ])
}

@Test(arguments: [
    "{\"primary\":{\"windowDurationMins\":300,\"resetsAt\":1}}",
    "{\"primary\":null,\"secondary\":null}",
    "null",
])
func codexWithoutNumbersIsUnreadable(limits: String) {
    #expect(throws: ProviderIssue.unreadable) { try codex(limits) }
}

@Test func codexNetworkErrorIsUnreadable() {
    let reply = Data(#"{"error":{"code":-32603,"message":"failed to fetch codex rate limits: error sending request"},"id":2}"#.utf8)
    #expect(throws: ProviderIssue.unreadable) { try CodexParser.parse(reply) }
}

@Test func codexAuthErrorIsNotSignedIn() {
    let reply = Data(#"{"error":{"code":-32600,"message":"codex account authentication required to read rate limits"},"id":2}"#.utf8)
    #expect(throws: ProviderIssue.notSignedIn) { try CodexParser.parse(reply) }
}

// MARK: Claude

@Test func claudeFixture() throws {
    #expect(try ClaudeParser.parse(fixture("claude"), now: now, timeZone: saigon) == [
        QuotaWindow(minutes: 300, usedPercent: 21, resetsAt: date("2026-12-23T06:20:00Z")),
        QuotaWindow(minutes: 10080, usedPercent: 18, resetsAt: date("2026-12-29T03:00:00Z")),
    ])
}

@Test func claudeSignedOut() {
    #expect(throws: ProviderIssue.notSignedIn) {
        try ClaudeParser.parse(fixture("claude-signed-out"), now: now, timeZone: saigon)
    }
}

@Test func claudeResetAcrossNewYear() throws {
    let windows = try claude(
        "Current week (all models): 5% used · resets Jan 2 at 12:05am (Asia/Saigon)", now: date("2026-12-28T00:00:00Z"))
    #expect(windows.first?.resetsAt == date("2027-01-01T17:05:00Z"))
}

@Test func claudeUsesTimeZoneInText() throws {
    let windows = try claude("Current session: 7% used · resets Dec 23 at 12pm (UTC)")
    #expect(windows == [QuotaWindow(minutes: 300, usedPercent: 7, resetsAt: date("2026-12-23T12:00:00Z"))])
}

@Test func claudeKeepsPercentWhenResetIsUnknown() throws {
    #expect(try claude("Current session: 0% used") == [QuotaWindow(minutes: 300, usedPercent: 0, resetsAt: nil)])
}

@Test func claudeUnknownTextIsUnreadable() {
    #expect(throws: ProviderIssue.unreadable) { try claude("Usage looks different now: 21 of 100") }
    #expect(throws: ProviderIssue.unreadable) { try ClaudeParser.parse(Data("oops".utf8), now: now, timeZone: saigon) }
}

// MARK: Antigravity

@Test func antigravityFixtureShowsOnlyGemini() throws {
    let windows = try AntigravityParser.parse(fixture("antigravity"))
    #expect(windows.map(\.minutes) == [300, 10080])
    #expect(windows.map { $0.usedPercent.rounded() } == [15, 20])
    #expect(windows.map(\.resetsAt) == [date("2026-12-23T07:09:49Z"), date("2026-12-29T03:01:00Z")])
}

@Test func antigravityTurnsRemainingIntoUsed() throws {
    let windows = try antigravity(#"[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.7}]}]"#)
    #expect(windows.count == 1)
    #expect(abs(windows[0].usedPercent - 30) < 0.001)
}

@Test(arguments: [
    #"[{"name":"Claude and GPT models","buckets":[{"window":"5h","remaining_fraction":0.7}]}]"#,
    #"[{"name":"Gemini Models","buckets":[{"window":"5h"}]}]"#,
    "[]",
])
func antigravityWithoutGeminiNumbersIsUnreadable(groups: String) {
    #expect(throws: ProviderIssue.unreadable) { try antigravity(groups) }
}

@Test func antigravitySignedOut() {
    let reply = Data("Error: Please sign in to view account usage. Launch the CLI without arguments to sign in.\n".utf8)
    #expect(throws: ProviderIssue.notSignedIn) { try AntigravityParser.parse(reply) }
}

@Test func antigravityIgnoresWarningsAroundJSON() throws {
    let reply = Data(("warning: something\n" + #"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":1}]}]}}}"# + "\n").utf8)
    #expect(try AntigravityParser.parse(reply) == [QuotaWindow(minutes: 10080, usedPercent: 0, resetsAt: nil)])
}
