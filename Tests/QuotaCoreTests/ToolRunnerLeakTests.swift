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

/// App chạy nhiều ngày và hỏi mỗi 5 phút, nên mỗi lần gọi phải đóng hết ống dữ liệu.
/// Các test khác chạy song song cũng mở ống, nên dùng số lần gọi lớn hơn hẳn mức nhiễu đó.
@Test func repeatedCallsDoNotLeakPipes() async throws {
    let before = openPipes()
    for _ in 0..<60 {
        _ = try await ToolRunner().run(URL(fileURLWithPath: "/bin/echo"), ["hi"], timeout: .milliseconds(300))
        _ = try await ToolRunner().converse(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "read a; echo '{\"id\":2}'; read b"],
            steps: [("{}", nil)], finalID: 2, timeout: .milliseconds(300))
    }
    // Đợi hẹn giờ quá hạn và hẹn giờ SIGKILL nhả phiên cuối cùng.
    try await Task.sleep(for: .milliseconds(1700))
    #expect(openPipes() - before < 30)
}
