import Foundation

public enum QuotaAlert: Equatable, Sendable {
    case nearlyOut(ProviderID, QuotaWindow)
    case recovered(ProviderID, QuotaWindow)
}

/// Remembers which limits were already reported, so each one alerts once, even after a relaunch.
/// Alerts at the red level, and counts as recovered only below the yellow level, so hovering around 90% does not repeat.
public struct AlertTracker: Codable, Equatable, Sendable {
    private struct Alerted: Codable, Equatable, Sendable { var resetsAt: Date? }
    private var alerted: [String: Alerted] = [:]

    public init() {}

    public mutating func update(_ id: ProviderID, _ windows: [QuotaWindow]) -> [QuotaAlert] {
        windows.compactMap { window in
            let key = "\(id.rawValue)/\(window.minutes)"
            switch level(for: window.usedPercent) {
            case .critical:
                if let old = alerted[key], !isLater(window, than: old.resetsAt) { return nil }
                alerted[key] = Alerted(resetsAt: window.resetsAt)
                return .nearlyOut(id, window)
            case .warning: return nil
            case .normal: return alerted.removeValue(forKey: key) != nil ? .recovered(id, window) : nil
            }
        }
    }

    /// A reset time that moved by more than half the window means a new window, even if the Mac slept through the reset.
    private func isLater(_ window: QuotaWindow, than old: Date?) -> Bool {
        guard let old, let new = window.resetsAt else { return false }
        return new.timeIntervalSince(old) > Double(window.minutes) * 30
    }
}

public func alertText(_ alert: QuotaAlert, name: String, language: Language, now: Date) -> (title: String, body: String) {
    switch alert {
    case .nearlyOut(_, let window):
        let frame = windowName(minutes: window.minutes, language: language)
        let used = Int(window.usedPercent.rounded(.down))
        let left = window.resetsAt.flatMap { $0 > now ? duration(until: $0, language: language, now: now) : nil }
        let title = window.usedPercent >= 100
            ? language.text(vi: "\(name) đã hết quota", en: "\(name) is out of quota")
            : language.text(vi: "\(name) sắp hết quota", en: "\(name) is almost out of quota")
        return (title, language.text(
            vi: "Khung \(frame) đã dùng \(used)%" + (left.map { ", còn \($0) nữa mới hồi." } ?? "."),
            en: "The \(frame) limit is \(used)% used." + (left.map { " Resets in \($0)." } ?? "")))
    case .recovered(_, let window):
        let frame = windowName(minutes: window.minutes, language: language)
        let used = Int(window.usedPercent.rounded())
        return (
            language.text(vi: "\(name) có quota lại rồi", en: "\(name) quota is back"),
            language.text(vi: "Khung \(frame) đã hồi, mới dùng \(used)%.", en: "The \(frame) limit has reset: \(used)% used so far."))
    }
}
