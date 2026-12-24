import Foundation
import QuotaCore
import Testing
@testable import QuotaWidget

/// A fake agent: each call returns the next number after a delay.
private actor FakeProvider: QuotaProvider {
    nonisolated let id: ProviderID
    private let delay: Int
    private(set) var calls = 0
    private var answers: [Double]

    init(_ answers: [Double], id: ProviderID = .claude, delay: Int = 200) {
        self.answers = answers
        self.id = id
        self.delay = delay
    }

    func fetch() async throws -> [QuotaWindow] {
        calls += 1
        let used = answers.count > 1 ? answers.removeFirst() : answers[0]
        try await Task.sleep(for: .milliseconds(delay))
        return [QuotaWindow(minutes: 300, usedPercent: used, resetsAt: nil)]
    }
}

@MainActor @Suite(.serialized) struct RefresherTests {
    private func used(_ refresher: Refresher) -> Double? { refresher.readings.first { $0.id == .claude }?.windows.first?.usedPercent }
    private func issue(_ refresher: Refresher) -> ProviderIssue? { refresher.readings.first { $0.id == .claude }?.issue }

    @Test func refreshAskedWhileBusyRunsAgainAfterwards() async throws {
        let fake = FakeProvider([11, 22])
        let refresher = Refresher(settings: Settings(), providers: [fake])
        refresher.refreshNow()
        refresher.refreshNow()
        try await Task.sleep(for: .milliseconds(900))
        #expect(await fake.calls == 2)
        #expect(used(refresher) == 22)
    }

    /// Asking one agent again must not trigger the others, or two agents would keep setting each other off.
    @Test func askingAgainDoesNotSetOffTheOthers() async throws {
        let claude = FakeProvider([1], delay: 100), codex = FakeProvider([2], id: .codex, delay: 150)
        let refresher = Refresher(settings: Settings(), providers: [claude, codex])
        refresher.refreshNow()
        refresher.refreshNow()
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await claude.calls == 2)
        #expect(await codex.calls == 2)
    }

    @Test func answerThatArrivesOfflineIsNotTrusted() async throws {
        let refresher = Refresher(settings: Settings(), providers: [FakeProvider([33])])
        refresher.networkChanged(online: true)
        try await Task.sleep(for: .milliseconds(50))
        refresher.networkChanged(online: false)
        try await Task.sleep(for: .milliseconds(500))
        #expect(issue(refresher) == .offline)
        #expect(used(refresher) != 33)
    }

    @Test func impossibleAnswerIsUnreadable() async throws {
        let refresher = Refresher(settings: Settings(), providers: [FakeProvider([1e30])])
        refresher.refreshNow()
        try await Task.sleep(for: .milliseconds(500))
        #expect(issue(refresher) == .unreadable)
        #expect(used(refresher) != 1e30)
    }

    // The Antigravity app renews its sign-in when the network returns. Asking its tool at the same moment
    // can make the two overwrite each other's Keychain entry, which signs the tool out.

    private func claudeAndGemini() -> (claude: FakeProvider, gemini: FakeProvider, refresher: Refresher) {
        let claude = FakeProvider([1], delay: 10), gemini = FakeProvider([2], id: .antigravity, delay: 10)
        return (claude, gemini, Refresher(settings: Settings(), providers: [claude, gemini], settleDelay: .milliseconds(800)))
    }

    @Test func geminiIsAskedAtOnceOnLaunch() async throws {
        let (_, gemini, refresher) = claudeAndGemini()
        refresher.networkChanged(online: true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await gemini.calls == 1)
    }

    @Test func geminiWaitsAfterTheNetworkReturns() async throws {
        let (claude, gemini, refresher) = claudeAndGemini()
        refresher.networkChanged(online: false)
        refresher.networkChanged(online: true)
        refresher.refreshOnSchedule()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await claude.calls >= 1)
        #expect(await gemini.calls == 0)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await gemini.calls == 1)
    }

    /// The 5-minute timer also fires while the Mac is briefly awake in the background, and right after waking.
    @Test func geminiWaitsDuringSleepAndAfterWaking() async throws {
        let (claude, gemini, refresher) = claudeAndGemini()
        refresher.goingToSleep()
        refresher.networkChanged(online: false)
        refresher.networkChanged(online: true)
        refresher.refreshOnSchedule()
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await claude.calls >= 1)
        #expect(await gemini.calls == 0)
        refresher.wokeUp()
        refresher.refreshOnSchedule()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await gemini.calls == 0)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await gemini.calls == 1)
    }

    @Test func geminiIsAskedAtOnceWhenTheUserAsks() async throws {
        let (_, gemini, refresher) = claudeAndGemini()
        refresher.networkChanged(online: false)
        refresher.networkChanged(online: true)
        refresher.refreshNow()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await gemini.calls == 1)
    }

    @Test func geminiShowsOfflineWhileWaiting() async throws {
        let (_, gemini, refresher) = claudeAndGemini()
        refresher.networkChanged(online: false)
        refresher.networkChanged(online: true)
        refresher.networkChanged(online: false)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await gemini.calls == 0)
        #expect(refresher.readings.first { $0.id == .antigravity }?.issue == .offline)
    }
}
