import Foundation

public enum QuotaAlert: Equatable, Sendable {
    case nearlyOut(ProviderID, QuotaWindow)
    case recovered(ProviderID, QuotaWindow)
}

/// Nhớ khung nào đã báo để mỗi lần cạn chỉ báo một lần, kể cả sau khi mở lại app.
/// Báo khi chạm mức đỏ, và chỉ coi là đã hồi khi xuống dưới mức vàng, để số nhấp nhô quanh 90% không báo lặp.
public struct AlertTracker: Codable, Equatable, Sendable {
    private var alerted: Set<String> = []

    public init() {}

    public mutating func update(_ id: ProviderID, _ windows: [QuotaWindow]) -> [QuotaAlert] {
        windows.compactMap { window in
            let key = "\(id.rawValue)/\(window.minutes)"
            switch level(for: window.usedPercent) {
            case .critical: return alerted.insert(key).inserted ? .nearlyOut(id, window) : nil
            case .warning: return nil
            case .normal: return alerted.remove(key) != nil ? .recovered(id, window) : nil
            }
        }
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
