import Darwin
import Foundation

/// Runs a vendor's command-line tool with a time limit and leaves no process behind.
public struct ToolRunner: Sendable {
    let extraEnvironment: [String: String]
    let registry: ToolRegistry

    public init(extraEnvironment: [String: String] = [:], registry: ToolRegistry = .shared) {
        self.extraEnvironment = extraEnvironment
        self.registry = registry
    }

    /// Runs until the tool exits and returns all of stdout, plus stderr if `includeErrors`.
    public func run(_ tool: URL, _ arguments: [String], timeout: Duration, includeErrors: Bool = false) async throws -> Data {
        try await ToolSession(steps: [], finalID: nil, includeErrors: includeErrors, registry: registry).start(tool, arguments, environment: environment, timeout: timeout)
    }

    /// Talks in JSON, one object per line. A step with `awaitID` must be answered before the next is sent.
    /// Returns the line whose `id == finalID`, then stops the tool.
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

/// The tools that are running, so all of them can be stopped if the app quits midway.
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

/// One run. All state is only touched on `queue`.
private final class ToolSession: @unchecked Sendable {
    /// A real answer is a few KB; anything longer than this is a tool stuck printing.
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
        // The tool may exit before we finish writing; SIGPIPE must not take the app down.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        // Once the tool has exited, do not wait for a child that still holds the pipe.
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

    /// Reads with DispatchIO instead of `readabilityHandler`, which leaves pipes open after each call.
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

    /// Stops the whole process group, even if the tool already exited and left children behind.
    /// `Process` always makes the tool the leader of its own group, so the group ID is the process ID.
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
