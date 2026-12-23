import AppKit
import Network
import QuotaCore

/// Asks for quota regularly and keeps the latest numbers of each agent.
@MainActor final class Refresher: ObservableObject {
    @Published private(set) var readings: [ProviderReading]

    /// Called whenever new numbers arrive.
    var onSuccess: ((ProviderID, [QuotaWindow]) -> Void)?

    private let settings: Settings
    private let providers: [any QuotaProvider]
    private let network = NWPathMonitor()
    private var online: Bool?
    private var running: Set<ProviderID> = []
    /// Asked to refresh while already asking, so ask again when done.
    private var pending: Set<ProviderID> = []
    private var timer: Timer?

    init(settings: Settings, providers: [any QuotaProvider] = [ClaudeProvider(), CodexProvider(), AntigravityProvider()]) {
        self.settings = settings
        self.providers = providers
        let saved = UserDefaults.standard.data(forKey: "readings").flatMap { try? JSONDecoder().decode([ProviderReading].self, from: $0) } ?? []
        readings = ProviderID.allCases.map { id in saved.first { $0.id == id && (try? checked($0.windows)) != nil } ?? ProviderReading(id: id) }
    }

    func start() {
        // The network monitor's first report is also the first refresh.
        network.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in self.networkChanged(online: online) }
        }
        network.start(queue: .main)

        let timer = Timer(timeInterval: 300, repeats: true) { _ in Task { @MainActor in self.refreshNow() } }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                // Wi-Fi is usually not up yet right after waking.
                try? await Task.sleep(for: .seconds(5))
                self.refreshNow()
            }
        }
    }

    /// Wi-Fi reports changes very often; only refresh when the network comes back or has just gone.
    func networkChanged(online: Bool) {
        guard self.online != online else { return }
        self.online = online
        refreshNow()
    }

    func refreshNow() {
        for provider in providers where settings.enabled.contains(provider.id) { refresh(provider) }
    }

    private func refresh(_ provider: any QuotaProvider) {
        // While offline, Claude's tool prints old numbers without saying so, so do not ask.
        guard online != false else {
            update(provider.id, .failure(.offline))
            return
        }
        guard running.insert(provider.id).inserted else {
            pending.insert(provider.id)
            return
        }
        Task {
            let result: Result<[QuotaWindow], ProviderIssue>
            do {
                result = .success(try checked(await provider.fetch()))
            } catch {
                result = .failure(error as? ProviderIssue ?? .unreadable)
            }
            running.remove(provider.id)
            let askAgain = pending.remove(provider.id) != nil
            // If the network dropped midway the answer may be old; `refresh` will record it as offline.
            if askAgain || online == false {
                refresh(provider)
            } else {
                update(provider.id, result)
            }
        }
    }

    private func update(_ id: ProviderID, _ result: Result<[QuotaWindow], ProviderIssue>) {
        guard let index = readings.firstIndex(where: { $0.id == id }) else { return }
        readings[index] = merge(readings[index], with: result, now: Date())
        UserDefaults.standard.set(try? JSONEncoder().encode(readings), forKey: "readings")
        if case .success(let windows) = result { onSuccess?(id, windows) }
    }
}
