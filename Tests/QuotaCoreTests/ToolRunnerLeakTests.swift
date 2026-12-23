import Darwin
import Foundation
import Testing
@testable import QuotaCore

private func openPipes() -> Int {
    (0..<Int32(getdtablesize())).filter { fd in
        var info = stat()
        return fstat(fd, &info) == 0 && info.st_mode & S_IFMT == S_IFIFO
    }.count
}

/// The app runs for days and asks every 5 minutes, so every call must close all of its pipes.
/// Other tests running in parallel open pipes too, so make far more calls than that noise.
@Test func repeatedCallsDoNotLeakPipes() async throws {
    let before = openPipes()
    for _ in 0..<60 {
        _ = try await ToolRunner().run(URL(fileURLWithPath: "/bin/echo"), ["hi"], timeout: .milliseconds(300))
        _ = try await ToolRunner().converse(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "read a; echo '{\"id\":2}'; read b"],
            steps: [("{}", nil)], finalID: 2, timeout: .milliseconds(300))
    }
    // Wait for the timeout and SIGKILL timers to release the last session.
    try await Task.sleep(for: .milliseconds(1700))
    #expect(openPipes() - before < 30)
}
