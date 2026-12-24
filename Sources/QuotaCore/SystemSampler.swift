import Foundation
import IOKit

public protocol SystemSampling: Sendable {
    func sample() async -> SystemStats
}

/// Reads the Mac's own counters. This needs no permission and starts no other program.
public actor SystemSampler: SystemSampling {
    private let host = mach_host_self()
    private var ticks: CPUTicks?
    private var disk: (stats: DiskStats?, readAt: ContinuousClock.Instant)?

    public init() {}

    /// `cpu` is the average since the previous call, so it is nil the first time.
    public func sample() -> SystemStats {
        let now = cpuTicks()
        let cpu = ticks.flatMap { old in now?.usedPercent(since: old) }
        ticks = now
        return SystemStats(cpu: cpu, gpu: gpu(), memory: memory(), disk: currentDisk())
    }

    private func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        let status = withIntegers(of: &info) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, $1) }
        guard status == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return CPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    /// Counted like Activity Monitor's "Memory Used": apps, wired and compressed, but not cached files.
    private func memory() -> MemoryStats? {
        var info = vm_statistics64()
        let status = withIntegers(of: &info) { host_statistics64(host, HOST_VM_INFO64, $0, $1) }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let apps = UInt64(info.internal_page_count) - min(UInt64(info.purgeable_count), UInt64(info.internal_page_count))
        let pages = apps + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        let total = ProcessInfo.processInfo.physicalMemory

        var pressure: Int32 = 0
        var size = MemoryLayout<Int32>.size
        // If this fails, pressure stays 0, which counts as normal.
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0)
        return MemoryStats(usedBytes: min(pages * UInt64(pageSize), total), totalBytes: total, level: memoryLevel(pressure: pressure))
    }

    /// The busiest graphics chip, for Macs that have two.
    private func gpu() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var busiest: Double?
        while case let chip = IOIteratorNext(iterator), chip != 0 {
            defer { IOObjectRelease(chip) }
            let numbers = IORegistryEntryCreateCFProperty(chip, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
            guard let used = (numbers?["Device Utilization %"] as? NSNumber)?.doubleValue else { continue }
            busiest = max(busiest ?? 0, min(max(used, 0), 100))
        }
        return busiest
    }

    /// Free space changes slowly and costs more to ask for, so twice a minute is enough.
    private func currentDisk() -> DiskStats? {
        if let disk, disk.readAt.duration(to: .now) < .seconds(30) { return disk.stats }
        let stats = readDisk()
        disk = (stats, .now)
        return stats
    }

    /// Counts space macOS can clear by itself as free, like Finder does.
    private func readDisk() -> DiskStats? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, total > 0 else { return nil }
        let free = [values.volumeAvailableCapacityForImportantUsage, values.volumeAvailableCapacity.map(Int64.init)].compactMap { $0 }.first { $0 > 0 }
        return free.map { DiskStats(freeBytes: min($0, Int64(total)), totalBytes: Int64(total)) }
    }

    /// The kernel fills these structs as a plain array of integers.
    private func withIntegers<T>(of value: inout T, _ call: (UnsafeMutablePointer<integer_t>, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t) -> kern_return_t {
        let length = MemoryLayout<T>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(length)
        return withUnsafeMutablePointer(to: &value) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: length) { call($0, &count) }
        }
    }
}
