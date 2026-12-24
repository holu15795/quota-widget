import Foundation

/// How busy the Mac is. Anything that cannot be read is nil, never zero.
public struct SystemStats: Equatable, Sendable {
    public var cpu: Double?
    public var gpu: Double?
    public var memory: MemoryStats?
    public var disk: DiskStats?

    public init(cpu: Double? = nil, gpu: Double? = nil, memory: MemoryStats? = nil, disk: DiskStats? = nil) {
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.disk = disk
    }
}

public struct MemoryStats: Equatable, Sendable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64
    public var level: UsageLevel

    public init(usedBytes: UInt64, totalBytes: UInt64, level: UsageLevel) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.level = level
    }

    public var usedPercent: Double { Double(usedBytes) / Double(max(totalBytes, 1)) * 100 }
}

public struct DiskStats: Equatable, Sendable {
    public var freeBytes: Int64
    public var totalBytes: Int64

    public init(freeBytes: Int64, totalBytes: Int64) {
        self.freeBytes = freeBytes
        self.totalBytes = totalBytes
    }

    public var usedPercent: Double { Double(totalBytes - freeBytes) / Double(max(totalBytes, 1)) * 100 }

    /// Later than the quota levels, since a disk at 80% is still fine.
    public var level: UsageLevel {
        switch usedPercent {
        case 95...: .critical
        case 90...: .warning
        default: .normal
        }
    }
}

/// macOS fills memory on purpose, so this follows its own pressure warning instead of how full memory is.
func memoryLevel(pressure: Int32) -> UsageLevel {
    switch pressure {
    case 4...: .critical
    case 2...: .warning
    default: .normal
    }
}

/// Processor time counted since the Mac started. The counters are 32-bit and wrap around to zero.
struct CPUTicks: Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    func usedPercent(since old: CPUTicks) -> Double? {
        let busy = UInt64(user &- old.user) + UInt64(system &- old.system) + UInt64(nice &- old.nice)
        let total = busy + UInt64(idle &- old.idle)
        return total == 0 ? nil : Double(busy) / Double(total) * 100
    }
}

public func memoryText(_ memory: MemoryStats, language: Language) -> String {
    let unit = Double(1 << 30)
    return "\(decimal(Double(memory.usedBytes) / unit, language))/\(Int((Double(memory.totalBytes) / unit).rounded())) GB"
}

public func diskText(_ disk: DiskStats, language: Language) -> String {
    let gigabytes = Double(disk.freeBytes) / 1e9
    let size = switch gigabytes {
    case 999.5...: decimal(gigabytes / 1000, language) + " TB"
    case 9.95...: "\(Int(gigabytes.rounded())) GB"
    default: decimal(gigabytes, language) + " GB"
    }
    return language.text(vi: "trống \(size)", en: "\(size) free")
}

private func decimal(_ value: Double, _ language: Language) -> String {
    let text = String(format: "%.1f", value)
    return language.text(vi: text.replacingOccurrences(of: ".", with: ","), en: text)
}
