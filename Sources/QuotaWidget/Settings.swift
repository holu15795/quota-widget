import Foundation
import QuotaCore

/// The user's settings, saved to UserDefaults automatically.
@MainActor final class Settings: ObservableObject {
    private let store = UserDefaults.standard

    /// How dark the background is; 0 is fully transparent.
    @Published var opacity: Double { didSet { store.set(opacity, forKey: "darkness") } }
    @Published var enabled: Set<ProviderID> { didSet { store.set(enabled.map(\.rawValue), forKey: "enabled") } }
    @Published var visible: Bool { didSet { store.set(visible, forKey: "visible") } }
    /// Shows CPU, GPU, memory and disk below the agents.
    @Published var showSystem: Bool { didSet { store.set(showSystem, forKey: "showSystem") } }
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
        store.register(defaults: ["darkness": 0.1, "visible": true, "alertsOn": true, "showSystem": true, "enabled": ProviderID.allCases.map(\.rawValue)])
        opacity = store.double(forKey: "darkness")
        visible = store.bool(forKey: "visible")
        showSystem = store.bool(forKey: "showSystem")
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
