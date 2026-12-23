import AppKit
import Network
import QuotaCore

/// Hỏi quota định kỳ và giữ số mới nhất của từng agent.
@MainActor final class Refresher: ObservableObject {
    @Published private(set) var readings: [ProviderReading]

    /// Được gọi mỗi khi có số mới lấy thành công.
    var onSuccess: ((ProviderID, [QuotaWindow]) -> Void)?

    private let settings: Settings
    private let providers: [any QuotaProvider]
    private let network = NWPathMonitor()
    private var online: Bool?
    private var running: Set<ProviderID> = []
    /// Được yêu cầu làm mới trong lúc đang hỏi, nên phải hỏi lại khi xong.
    private var pending: Set<ProviderID> = []
    private var timer: Timer?

    init(settings: Settings, providers: [any QuotaProvider] = [ClaudeProvider(), CodexProvider(), AntigravityProvider()]) {
        self.settings = settings
        self.providers = providers
        let saved = UserDefaults.standard.data(forKey: "readings").flatMap { try? JSONDecoder().decode([ProviderReading].self, from: $0) } ?? []
        readings = ProviderID.allCases.map { id in saved.first { $0.id == id && (try? checked($0.windows)) != nil } ?? ProviderReading(id: id) }
    }

    func start() {
        // Lần báo đầu tiên của bộ theo dõi mạng cũng là lần làm mới đầu tiên.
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
                // Vừa thức thì Wi-Fi thường chưa lên.
                try? await Task.sleep(for: .seconds(5))
                self.refreshNow()
            }
        }
    }

    /// Wi-Fi báo thay đổi rất thường xuyên; chỉ làm mới khi có mạng lại hoặc vừa mất mạng.
    func networkChanged(online: Bool) {
        guard self.online != online else { return }
        self.online = online
        refreshNow()
    }

    func refreshNow() {
        for provider in providers where settings.enabled.contains(provider.id) { refresh(provider) }
    }

    private func refresh(_ provider: any QuotaProvider) {
        // Khi mất mạng, công cụ Claude vẫn in số cũ mà không báo, nên không hỏi.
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
            // Mất mạng giữa chừng thì câu trả lời có thể là số cũ; `refresh` sẽ ghi là mất mạng.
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
