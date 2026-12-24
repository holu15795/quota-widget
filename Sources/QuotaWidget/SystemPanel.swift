import QuotaCore
import SwiftUI

/// The Mac's own numbers, one bar each, below the agents.
struct SystemPanel: View {
    /// Lines up with the outer edges of three agent rings.
    private static let width: CGFloat = 250
    /// Darker than behind the rings, since thin bars and small text get lost over dense text.
    private static let backing = 0.6
    private static let normal = Color(red: 0.80, green: 0.86, blue: 0.95)

    @ObservedObject var monitor: SystemMonitor
    let language: Language

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.name) { row in
                HStack(spacing: 7) {
                    Text(row.name).frame(width: 34, alignment: .leading)
                    Bar(percent: row.percent, color: row.level.color ?? Self.normal)
                    Text(row.value).frame(width: 70, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.name), \(row.value)")
            }
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(width: Self.width)
        .background(RoundedRectangle(cornerRadius: 11).fill(.black.opacity(Self.backing)))
    }

    private struct Row {
        var name: String
        var percent: Double?
        var value: String
        /// The processor and graphics chip stay normal: running at full speed is their job, not a problem.
        var level = UsageLevel.normal
    }

    /// A Mac without a readable graphics chip simply has no GPU row.
    private var rows: [Row] {
        let stats = monitor.stats ?? SystemStats()
        func percent(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))%" } ?? "–" }
        return [
            Row(name: "CPU", percent: stats.cpu, value: percent(stats.cpu)),
            monitor.stats != nil && stats.gpu == nil ? nil : Row(name: "GPU", percent: stats.gpu, value: percent(stats.gpu)),
            Row(name: "RAM", percent: stats.memory?.usedPercent, value: stats.memory.map { memoryText($0, language: language) } ?? "–",
                level: stats.memory?.level ?? .normal),
            Row(name: language.text(vi: "Ổ đĩa", en: "Disk"), percent: stats.disk?.usedPercent,
                value: stats.disk.map { diskText($0, language: language) } ?? "–", level: stats.disk?.level ?? .normal),
        ].compactMap { $0 }
    }
}

private struct Bar: View {
    let percent: Double?
    let color: Color

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                // Never narrower than its own round ends.
                if let percent {
                    Capsule().fill(color).frame(width: max(area.size.height, area.size.width * min(max(percent, 0), 100) / 100))
                }
            }
        }
        .frame(height: 5)
    }
}

extension UsageLevel {
    /// nil at the normal level, where each part of the widget has its own colour.
    var color: Color? {
        switch self {
        case .normal: nil
        case .warning: Color(red: 1, green: 0.82, blue: 0.2)
        case .critical: Color(red: 1, green: 0.23, blue: 0.2)
        }
    }
}
