import QuotaCore
import SwiftUI

/// On while ⌥ is held and the pointer is over the widget.
@MainActor final class DragState: ObservableObject {
    @Published var ready = false
}

/// One ring per agent, with the Mac's own numbers below.
/// The outer ring is the short limit (5 hours), the inner one the long limit (weekly).
struct QuotaView: View {
    static let cornerRadius: CGFloat = 22

    @ObservedObject var refresher: Refresher
    @ObservedObject var settings: Settings
    @ObservedObject var drag: DragState
    /// Not observed here, so its updates every 2 seconds only redraw `SystemPanel`.
    let system: SystemMonitor

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .circular)
        let shown = refresher.readings.filter { settings.enabled.contains($0.id) }
        VStack(spacing: 9) {
            if !shown.isEmpty {
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    HStack(alignment: .top, spacing: 2) {
                        ForEach(shown, id: \.id) { AgentRing(reading: $0, language: settings.language, now: context.date) }
                    }
                }
            }
            if settings.showSystem {
                SystemPanel(monitor: system, language: settings.language)
            } else if shown.isEmpty {
                Text(settings.language.text(vi: "Chưa chọn agent nào", en: "No agent selected")).font(.system(size: 11, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 1)
        .padding(.horizontal, 8)
        .padding(.vertical, 11)
        .background(CardSurface(shape: shape, darkness: settings.opacity))
        .overlay(shape.strokeBorder(.white.opacity(drag.ready ? 0.9 : 0), lineWidth: 1.5))
        .fixedSize()
        .environment(\.colorScheme, .dark)
    }
}

/// A transparent background without blur, so the content behind stays readable.
/// The thin bright border keeps the widget's shape visible on dark backgrounds.
private struct CardSurface: View {
    let shape: RoundedRectangle
    let darkness: Double

    var body: some View {
        ZStack {
            shape.fill(.black.opacity(darkness))
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.14), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        }
    }
}

private struct AgentRing: View {
    /// A backing right behind the rings and labels, so they stay readable over dense text.
    static let backing = 0.45

    let reading: ProviderReading
    let language: Language
    let now: Date

    var body: some View {
        let stale = reading.isStale(now: now)
        let main = headline(reading.windows)
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(.black.opacity(Self.backing)).frame(width: 57, height: 57)
                Ring(percent: reading.windows.first?.usedPercent ?? 0, color: color(reading.windows.first), width: 4.5)
                    .frame(width: 58, height: 58)
                if reading.windows.count > 1 {
                    Ring(percent: reading.windows[1].usedPercent, color: color(reading.windows[1]).opacity(0.7), width: 3)
                        .frame(width: 45, height: 45)
                }
                // At the red level the centre is filled, so a glance cannot confuse it with Claude's orange.
                if let main, level(for: main.usedPercent) == .critical { Circle().fill(color(main)).frame(width: 36, height: 36) }
                if let main { number(main) } else { Text("–").font(.system(size: 16, weight: .bold, design: .rounded)).opacity(0.6) }
            }
            .opacity(stale && main != nil ? 0.55 : 1)
            VStack(spacing: 1) {
                Text(reading.id.title).font(.system(size: 11.5, weight: .semibold, design: .rounded))
                ForEach(captions(main, stale: stale), id: \.self) {
                    Text($0).font(.system(size: 10, design: .rounded).monospacedDigit()).opacity(0.78)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(Self.backing)))
        }
        .frame(width: 86)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func number(_ window: QuotaWindow) -> some View {
        let value = Int(window.usedPercent.rounded())
        return HStack(alignment: .firstTextBaseline, spacing: 0.5) {
            // Three digits are smaller so they do not touch the inner ring.
            Text("\(value)").font(.system(size: value > 99 ? 12 : 15, weight: .bold, design: .rounded).monospacedDigit())
            Text("%").font(.system(size: value > 99 ? 7 : 8.5, weight: .bold, design: .rounded)).opacity(0.8)
        }
        .foregroundStyle(level(for: window.usedPercent) == .warning ? color(window) : .white)
    }

    /// Normally the reset time. For old numbers, the reason and when they were read.
    private func captions(_ main: QuotaWindow?, stale: Bool) -> [String] {
        guard let main else { return [issue ?? language.text(vi: "đang lấy số…", en: "loading…")] }
        guard stale else {
            let left = countdown(to: main.resetsAt, language: language, now: now)
            return [main.minutes == 300 ? left : "\(windowName(minutes: main.minutes, language: language)) \(left)"]
        }
        let time = reading.fetchedAt.map { fetched in
            guard Calendar.current.isDate(fetched, inSameDayAs: now) else {
                return language.text(vi: "lúc " + clock(fetched, "\(day: .defaultDigits)/\(month: .defaultDigits)"),
                    en: "on " + clock(fetched, "\(month: .abbreviated) \(day: .defaultDigits)"))
            }
            return language.text(vi: "lúc ", en: "at ") + clock(fetched, "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)")
        }
        return [issue ?? language.text(vi: "số cũ", en: "old data"), time].compactMap { $0 }
    }

    private func clock(_ date: Date, _ format: Date.FormatString) -> String {
        date.formatted(Date.VerbatimFormatStyle(format: format, locale: Locale(identifier: "en_US"), timeZone: .current, calendar: .current))
    }

    private var issue: String? { reading.issue.map { issueText($0, language: language) } }

    private func color(_ window: QuotaWindow?) -> Color {
        level(for: window?.usedPercent ?? 0).color ?? reading.id.color
    }

    private var spoken: String {
        let numbers = reading.windows.map { window in
            let name = windowName(minutes: window.minutes, language: language)
            let used = Int(window.usedPercent.rounded())
            return language.text(vi: "\(name) đã dùng \(used)%, ", en: "\(name) \(used)% used, ") + countdown(to: window.resetsAt, language: language, now: now)
        }
        return ([reading.id.title] + numbers + [issue].compactMap { $0 }).joined(separator: ", ")
    }
}

private struct Ring: View {
    let percent: Double
    let color: Color
    let width: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(.black.opacity(0.25), lineWidth: width)
            Circle().stroke(.white.opacity(0.25), lineWidth: width)
            Circle()
                .trim(from: 0, to: min(max(percent, 0), 100) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.6), value: percent)
        }
        .padding(width / 2)
    }
}

extension ProviderID {
    /// Colours to tell agents apart, not the vendors' official colours or logos.
    var color: Color {
        switch self {
        case .claude: Color(red: 0.96, green: 0.62, blue: 0.47)
        case .codex: Color(red: 0.40, green: 0.85, blue: 0.70)
        case .antigravity: Color(red: 0.52, green: 0.68, blue: 1.0)
        }
    }
}
