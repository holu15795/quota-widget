import Foundation
import QuotaCore

/// Thiết lập của người dùng, tự lưu vào UserDefaults.
@MainActor final class Settings: ObservableObject {
    private let store = UserDefaults.standard

    /// Độ đậm của nền, 0 là trong suốt hoàn toàn.
    @Published var opacity: Double { didSet { store.set(opacity, forKey: "darkness") } }
    @Published var enabled: Set<ProviderID> { didSet { store.set(enabled.map(\.rawValue), forKey: "enabled") } }
    @Published var visible: Bool { didSet { store.set(visible, forKey: "visible") } }
    @Published var language: Language { didSet { store.set(language.rawValue, forKey: "language") } }
    @Published var alerts: Bool { didSet { store.set(alerts, forKey: "alertsOn") } }

    var topLeft: CGPoint? {
        get {
            guard let point = store.array(forKey: "topLeft") as? [Double], point.count == 2 else { return nil }
            return CGPoint(x: point[0], y: point[1])
        }
        set { store.set(newValue.map { [Double($0.x), Double($0.y)] }, forKey: "topLeft") }
    }

    init() {
        store.register(defaults: ["darkness": 0.1, "visible": true, "alertsOn": true, "enabled": ProviderID.allCases.map(\.rawValue)])
        opacity = store.double(forKey: "darkness")
        visible = store.bool(forKey: "visible")
        language = store.string(forKey: "language").flatMap(Language.init) ?? Language(preferred: Locale.preferredLanguages)
        alerts = store.bool(forKey: "alertsOn")
        enabled = Set((store.stringArray(forKey: "enabled") ?? []).compactMap(ProviderID.init))
    }
}

extension ProviderID {
    var title: String {
        switch self {
        case .claude: "Claude"
        case .codex: "ChatGPT"
        case .antigravity: "Gemini"
        }
    }
}
