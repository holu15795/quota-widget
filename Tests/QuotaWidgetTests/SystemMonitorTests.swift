import QuotaCore
import Testing
@testable import QuotaWidget

private actor FakeSampler: SystemSampling {
    private(set) var samples = 0

    func sample() async -> SystemStats {
        samples += 1
        return SystemStats(cpu: samples == 1 ? nil : Double(samples))
    }
}

@MainActor @Suite(.serialized) struct SystemMonitorTests {
    private func monitor(_ fake: FakeSampler) -> SystemMonitor {
        SystemMonitor(interval: .milliseconds(50), warmUp: .milliseconds(10), makeSampler: { fake })
    }

    /// The first reading has no CPU number yet, so it is never shown.
    @Test func showsNumbersOnlyOnceCPUIsKnown() async throws {
        let monitor = monitor(FakeSampler())
        var seen: [SystemStats?] = []
        let watch = monitor.$stats.sink { seen.append($0) }
        monitor.run(true)
        try await Task.sleep(for: .milliseconds(500))
        monitor.run(false)
        watch.cancel()
        #expect(seen.count > 2)
        #expect(seen.dropFirst().allSatisfy { $0?.cpu != nil })
    }

    @Test func readsNothingWhileStopped() async throws {
        let fake = FakeSampler(), monitor = monitor(fake)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await fake.samples == 0)
        monitor.run(true)
        try await Task.sleep(for: .milliseconds(300))
        monitor.run(false)
        try await Task.sleep(for: .milliseconds(200))
        let stopped = await fake.samples
        #expect(stopped > 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(await fake.samples == stopped)
    }

    @Test func startingTwiceDoesNotReadTwiceAsOften() async throws {
        let fake = FakeSampler()
        let monitor = SystemMonitor(interval: .seconds(60), warmUp: .milliseconds(10), makeSampler: { fake })
        monitor.run(true)
        monitor.run(true)
        try await Task.sleep(for: .milliseconds(300))
        monitor.run(false)
        #expect(await fake.samples == 2)
    }
}
