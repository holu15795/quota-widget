import AppKit
import Combine
import QuotaCore

/// Keeps the Mac's own numbers fresh, but only while someone can see them.
@MainActor final class SystemMonitor: ObservableObject {
    @Published private(set) var stats: SystemStats?

    private let interval: Duration
    private let warmUp: Duration
    private let makeSampler: @Sendable () -> any SystemSampling
    private var loop: Task<Void, Never>?
    private let screenOn = CurrentValueSubject<Bool, Never>(true)
    private var watchers: Set<AnyCancellable> = []

    init(interval: Duration = .seconds(2), warmUp: Duration = .milliseconds(500),
         makeSampler: @escaping @Sendable () -> any SystemSampling = { SystemSampler() }) {
        self.interval = interval
        self.warmUp = warmUp
        self.makeSampler = makeSampler
    }

    /// Runs while the widget and its system part are shown and the screen is on.
    func follow(_ settings: Settings) {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification).map { _ in false }
            .merge(with: workspace.publisher(for: NSWorkspace.screensDidWakeNotification).map { _ in true })
            .sink { [screenOn] in screenOn.send($0) }.store(in: &watchers)
        settings.$visible.combineLatest(settings.$showSystem, screenOn).map { $0 && $1 && $2 }
            .removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] in self?.run($0) }.store(in: &watchers)
    }

    func run(_ on: Bool) {
        guard on != (loop != nil) else { return }
        loop?.cancel()
        loop = nil
        guard on else { return }
        // A new sampler each time, so the first CPU number does not average over the time it was stopped.
        loop = Task { [weak self, interval, sampler = makeSampler()] in
            guard let warmUp = self?.warmUp else { return }
            _ = await sampler.sample()
            try? await Task.sleep(for: warmUp)
            while !Task.isCancelled {
                let stats = await sampler.sample()
                guard !Task.isCancelled, let self else { return }
                self.stats = stats
                try? await Task.sleep(for: interval, tolerance: interval / 4)
            }
        }
    }
}
