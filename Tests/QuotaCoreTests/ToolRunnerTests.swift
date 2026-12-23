import Foundation
import Testing
@testable import QuotaCore

private let sh = URL(fileURLWithPath: "/bin/sh")

private func isRunning(_ marker: String) throws -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    p.arguments = ["-f", marker]
    p.standardOutput = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    return p.terminationStatus == 0
}

@Test func runReturnsOutput() async throws {
    let out = try await ToolRunner().run(URL(fileURLWithPath: "/bin/echo"), ["hi"], timeout: .seconds(5))
    #expect(String(decoding: out, as: UTF8.self) == "hi\n")
}

@Test func runStopsHungToolAndItsChildren() async throws {
    // 987.125 and 987.25 are unusual durations, used to find exactly this test's processes.
    let start = Date()
    await #expect(throws: ProviderIssue.timedOut) {
        _ = try await ToolRunner().run(sh, ["-c", "sleep 987.125 & sleep 987.25"], timeout: .seconds(1))
    }
    #expect(Date().timeIntervalSince(start) < 3)
    try await Task.sleep(for: .milliseconds(1500))
    #expect(try !isRunning("sleep 987.125"))
    #expect(try !isRunning("sleep 987.25"))
}

@Test func runStopsToolThatIgnoresTermination() async throws {
    await #expect(throws: ProviderIssue.timedOut) {
        _ = try await ToolRunner().run(sh, ["-c", "trap '' TERM; while true; do sleep 0.0517; done"], timeout: .seconds(1))
    }
    try await Task.sleep(for: .milliseconds(1800))
    #expect(try !isRunning("sleep 0.0517"))
}

@Test func runHandlesLargeOutput() async throws {
    let out = try await ToolRunner().run(sh, ["-c", "head -c 1048576 /dev/zero"], timeout: .seconds(10))
    #expect(out.count == 1_048_576)
}

@Test func runReportsMissingTool() async throws {
    await #expect(throws: ProviderIssue.notInstalled) {
        _ = try await ToolRunner().run(URL(fileURLWithPath: "/does/not/exist"), [], timeout: .seconds(5))
    }
}

@Test func runPassesOnlyMinimalEnvironment() async throws {
    let out = try await ToolRunner(extraEnvironment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"])
        .run(URL(fileURLWithPath: "/usr/bin/env"), [], timeout: .seconds(5))
    let names = Set(String(decoding: out, as: UTF8.self).split(separator: "\n").compactMap { $0.split(separator: "=").first.map(String.init) })
    #expect(names == ["HOME", "USER", "PATH", "TERM", "AGY_CLI_DISABLE_AUTO_UPDATE"])
}

@Test func converseWaitsForReplyBeforeNextLine() async throws {
    // A fake script: it only answers question 2 if question 1 was answered.
    let script = """
    read a; echo 'log noise'; echo '{"id":1,"result":{}}'
    read b; read c; echo "{\\"id\\":2,\\"result\\":{\\"echo\\":$c}}"
    sleep 987.375
    """
    let out = try await ToolRunner().converse(
        sh, ["-c", script],
        steps: [("{\"id\":1}", 1), ("{\"note\":true}", nil), ("{\"id\":2}", nil)],
        finalID: 2, timeout: .seconds(5))
    #expect(String(decoding: out, as: UTF8.self) == "{\"id\":2,\"result\":{\"echo\":{\"id\":2}}}")
    try await Task.sleep(for: .milliseconds(1500))
    #expect(try !isRunning("sleep 987.375"))
}

@Test func converseReportsToolThatQuitsEarly() async throws {
    await #expect(throws: ProviderIssue.unreadable) {
        _ = try await ToolRunner().converse(sh, ["-c", "exit 0"], steps: [("{\"id\":1}", 1)], finalID: 2, timeout: .seconds(5))
    }
}

@Test func runCanIncludeErrorText() async throws {
    let out = try await ToolRunner().run(sh, ["-c", "echo failed >&2; exit 1"], timeout: .seconds(5), includeErrors: true)
    #expect(String(decoding: out, as: UTF8.self) == "failed\n")
}

// MARK: No process left behind

@Test func runStopsChildrenLeftBehindByAFinishedTool() async throws {
    let out = try await ToolRunner().run(sh, ["-c", "sleep 987.5 >/dev/null 2>&1 & echo done"], timeout: .seconds(5))
    #expect(String(decoding: out, as: UTF8.self) == "done\n")
    try await Task.sleep(for: .milliseconds(1500))
    #expect(try !isRunning("sleep 987.5"))
}

@Test func runReturnsWhenOnlyAChildKeepsTheOutputOpen() async throws {
    let start = Date()
    let out = try await ToolRunner().run(sh, ["-c", "sleep 987.625 & echo done"], timeout: .seconds(10))
    #expect(String(decoding: out, as: UTF8.self) == "done\n")
    #expect(Date().timeIntervalSince(start) < 5)
    try await Task.sleep(for: .milliseconds(1500))
    #expect(try !isRunning("sleep 987.625"))
}

@Test func quittingStopsToolsThatAreStillRunning() async throws {
    let registry = ToolRegistry()
    let call = Task { try await ToolRunner(registry: registry).run(sh, ["-c", "trap '' TERM; sleep 987.75 & sleep 987.875"], timeout: .seconds(20)) }
    try await Task.sleep(for: .milliseconds(700))
    #expect(try isRunning("sleep 987.875"))
    registry.stopAll()
    try await Task.sleep(for: .milliseconds(300))
    #expect(try !isRunning("sleep 987.75"))
    #expect(try !isRunning("sleep 987.875"))
    _ = try? await call.value
}

@Test func endlessOutputIsCutOff() async throws {
    let start = Date()
    await #expect(throws: ProviderIssue.unreadable) {
        _ = try await ToolRunner().run(URL(fileURLWithPath: "/usr/bin/yes"), ["quota-widget-test"], timeout: .seconds(10))
    }
    #expect(Date().timeIntervalSince(start) < 5)
}
