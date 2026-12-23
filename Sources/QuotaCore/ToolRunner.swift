import Darwin
import Foundation

/// Chạy công cụ dòng lệnh của hãng, có giới hạn thời gian và không để lại tiến trình.
public struct ToolRunner: Sendable {
    let extraEnvironment: [String: String]
    let registry: ToolRegistry

    public init(extraEnvironment: [String: String] = [:], registry: ToolRegistry = .shared) {
        self.extraEnvironment = extraEnvironment
        self.registry = registry
    }

    /// Chạy tới khi công cụ kết thúc và trả về toàn bộ stdout, kèm cả stderr nếu `includeErrors`.
    public func run(_ tool: URL, _ arguments: [String], timeout: Duration, includeErrors: Bool = false) async throws -> Data {
        try await ToolSession(steps: [], finalID: nil, includeErrors: includeErrors, registry: registry).start(tool, arguments, environment: environment, timeout: timeout)
    }

    /// Nói chuyện bằng JSON từng dòng. Bước có `awaitID` phải được trả lời rồi mới gửi bước kế.
    /// Trả về dòng có `id == finalID`, sau đó dừng công cụ.
    public func converse(
        _ tool: URL, _ arguments: [String], steps: [(line: String, awaitID: Int?)], finalID: Int, timeout: Duration
    ) async throws -> Data {
        try await ToolSession(steps: steps, finalID: finalID, includeErrors: false, registry: registry).start(tool, arguments, environment: environment, timeout: timeout)
    }

    private var environment: [String: String] {
        [
            "HOME": NSHomeDirectory(),
            "USER": NSUserName(),
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "TERM": "dumb",
        ].merging(extraEnvironment) { _, new in new }
    }
}

/// Các công cụ đang chạy, để dừng hết khi app thoát giữa chừng.
public final class ToolRegistry: @unchecked Sendable {
    public static let shared = ToolRegistry()
    private let lock = NSLock()
    private var groups: Set<pid_t> = []

    public init() {}

    func add(_ pid: pid_t) { lock.withLock { _ = groups.insert(pid) } }
    func remove(_ pid: pid_t) { lock.withLock { _ = groups.remove(pid) } }

    public func stopAll() {
        let running = lock.withLock { groups }
        guard !running.isEmpty else { return }
        for pid in running { kill(-pid, SIGTERM) }
        usleep(150_000)
        for pid in running { kill(-pid, SIGKILL) }
    }
}

/// Một lần chạy. Mọi trạng thái chỉ được đụng tới trên `queue`.
private final class ToolSession: @unchecked Sendable {
    /// Câu trả lời thật chỉ vài KB; dài hơn mức này là công cụ bị lỗi in lặp.
    private static let maxOutput = 4 << 20
    private let queue = DispatchQueue(label: "quota.tool")
    private let registry: ToolRegistry
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let finalID: Int?
    private let includeErrors: Bool
    private var steps: [(line: String, awaitID: Int?)]
    private var awaiting: Int?
    private var received = Data()
    private var scanned = 0
    private var continuation: CheckedContinuation<Data, any Error>?
    private var reader: DispatchIO?

    init(steps: [(line: String, awaitID: Int?)], finalID: Int?, includeErrors: Bool, registry: ToolRegistry) {
        self.registry = registry
        self.steps = steps
        self.finalID = finalID
        self.includeErrors = includeErrors
    }

    func start(_ tool: URL, _ arguments: [String], environment: [String: String], timeout: Duration) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.launch(tool, arguments, environment, timeout)
            }
        }
    }

    private func launch(_ tool: URL, _ arguments: [String], _ environment: [String: String], _ timeout: Duration) {
        process.executableURL = tool
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardOutput = output
        process.standardError = includeErrors ? output : FileHandle.nullDevice
        process.standardInput = finalID == nil ? FileHandle.nullDevice : input
        // Công cụ có thể thoát trước khi ta ghi xong; không để SIGPIPE làm tắt cả app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        // Công cụ đã thoát mà tiến trình con còn giữ ống thì không đợi con nữa.
        process.terminationHandler = { _ in
            self.queue.asyncAfter(deadline: .now() + 0.5) {
                self.process.terminationHandler = nil
                self.receive(Data())
            }
        }
        do {
            try process.run()
            registry.add(process.processIdentifier)
        } catch {
            process.terminationHandler = nil
            finish(.failure(ProviderIssue.notInstalled))
            return
        }
        startReading()
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        queue.asyncAfter(deadline: .now() + seconds) { self.finish(.failure(ProviderIssue.timedOut)) }
        sendNextSteps()
    }

    /// Đọc bằng DispatchIO thay cho `readabilityHandler`, vì cách kia không đóng ống sau mỗi lần gọi.
    private func startReading() {
        let descriptor = dup(output.fileHandleForReading.fileDescriptor)
        try? output.fileHandleForReading.close()
        let reader = DispatchIO(type: .stream, fileDescriptor: descriptor, queue: queue) { _ in close(descriptor) }
        reader.setLimit(lowWater: 1)
        reader.read(offset: 0, length: Int.max, queue: queue) { done, data, _ in
            if let data, !data.isEmpty { self.receive(Data(data)) }
            if done { self.receive(Data()) }
        }
        self.reader = reader
    }

    private func receive(_ chunk: Data) {
        guard continuation != nil else { return }
        if chunk.isEmpty {
            finish(finalID == nil ? .success(received) : .failure(ProviderIssue.unreadable))
            return
        }
        received.append(chunk)
        guard received.count <= Self.maxOutput else {
            finish(.failure(ProviderIssue.unreadable))
            return
        }
        guard let finalID else { return }
        while let newline = received[scanned...].firstIndex(of: 0x0A) {
            let line = received[scanned..<newline]
            scanned = newline + 1
            guard let id = Self.replyID(line) else { continue }
            if id == finalID {
                finish(.success(Data(line)))
                return
            }
            if id == awaiting {
                awaiting = nil
                sendNextSteps()
            }
        }
    }

    private func sendNextSteps() {
        while awaiting == nil, !steps.isEmpty {
            let step = steps.removeFirst()
            awaiting = step.awaitID
            try? input.fileHandleForWriting.write(contentsOf: Data((step.line + "\n").utf8))
        }
    }

    private static func replyID(_ line: Data) -> Int? {
        (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?["id"] as? Int
    }

    private func finish(_ result: Result<Data, any Error>) {
        guard let continuation else { return }
        self.continuation = nil
        reader?.close(flags: .stop)
        reader = nil
        stopProcess()
        continuation.resume(with: result)
    }

    /// Dừng cả nhóm tiến trình, kể cả khi công cụ đã tự thoát mà để lại tiến trình con.
    /// `Process` luôn cho công cụ đứng đầu một nhóm riêng, nên mã nhóm chính là mã tiến trình.
    private func stopProcess() {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        try? input.fileHandleForWriting.close()
        kill(-pid, SIGTERM)
        queue.asyncAfter(deadline: .now() + 1) {
            kill(-pid, SIGKILL)
            self.registry.remove(pid)
        }
    }
}
