import Foundation
import Testing
@testable import QuotaCore

@Test func cpuIsTheBusyShareBetweenTwoReadings() {
    let before = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
    let after = CPUTicks(user: 130, system: 60, idle: 900, nice: 10)
    #expect(after.usedPercent(since: before) == 50)
}

@Test func cpuIsUnknownWhenNothingWasCounted() {
    let ticks = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
    #expect(ticks.usedPercent(since: ticks) == nil)
}

/// The counters are 32-bit and start again from zero after a few weeks of uptime.
@Test func cpuSurvivesCounterWrapAround() {
    let before = CPUTicks(user: .max - 9, system: 0, idle: 100, nice: 0)
    let after = CPUTicks(user: 15, system: 0, idle: 175, nice: 0)
    #expect(after.usedPercent(since: before) == 25)
}

/// macOS fills memory on purpose, so the colour follows its own warning, not how full it is.
@Test func memoryLevelFollowsMacOSPressure() {
    #expect(memoryLevel(pressure: 1) == .normal)
    #expect(memoryLevel(pressure: 2) == .warning)
    #expect(memoryLevel(pressure: 4) == .critical)
    #expect(memoryLevel(pressure: 0) == .normal)
}

@Test func diskWarnsFrom90AndTurnsRedFrom95() {
    #expect(DiskStats(freeBytes: 101, totalBytes: 1000).level == .normal)
    #expect(DiskStats(freeBytes: 100, totalBytes: 1000).level == .warning)
    #expect(DiskStats(freeBytes: 51, totalBytes: 1000).level == .warning)
    #expect(DiskStats(freeBytes: 50, totalBytes: 1000).level == .critical)
}

/// Memory is counted in units of 1024 like Activity Monitor, disks in units of 1000 like Finder.
@Test func sizesReadLikeMacOSShowsThem() {
    let gib = UInt64(1 << 30)
    let memory = MemoryStats(usedBytes: gib * 197 / 10, totalBytes: 24 * gib, level: .normal)
    #expect(memoryText(memory, language: .vi) == "19,7/24 GB")
    #expect(memoryText(memory, language: .en) == "19.7/24 GB")
    #expect(diskText(DiskStats(freeBytes: 32_590_984_967, totalBytes: 994_662_584_320), language: .vi) == "trống 33 GB")
    #expect(diskText(DiskStats(freeBytes: 32_590_984_967, totalBytes: 994_662_584_320), language: .en) == "33 GB free")
    #expect(diskText(DiskStats(freeBytes: 4_200_000_000, totalBytes: 500_000_000_000), language: .vi) == "trống 4,2 GB")
    #expect(diskText(DiskStats(freeBytes: 1_240_000_000_000, totalBytes: 2_000_000_000_000), language: .en) == "1.2 TB free")
    #expect(diskText(DiskStats(freeBytes: 999_700_000_000, totalBytes: 2_000_000_000_000), language: .en) == "1.0 TB free")
}

/// Reads this Mac for real. Virtual machines may have no GPU, so that one can be missing.
@Test func readsThisMac() async throws {
    let sampler = SystemSampler()
    #expect(await sampler.sample().cpu == nil)
    try await Task.sleep(for: .milliseconds(300))
    let stats = await sampler.sample()

    let cpu = try #require(stats.cpu)
    #expect((0...100).contains(cpu))
    if let gpu = stats.gpu { #expect((0...100).contains(gpu)) }
    let memory = try #require(stats.memory)
    #expect(memory.totalBytes == ProcessInfo.processInfo.physicalMemory)
    #expect(memory.usedBytes > 0 && memory.usedBytes <= memory.totalBytes)
    let disk = try #require(stats.disk)
    #expect(disk.freeBytes > 0 && disk.freeBytes < disk.totalBytes)
}
