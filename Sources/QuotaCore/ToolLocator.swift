import Foundation

/// Finds the vendors' tools on this Mac. Called on every refresh, because app updates change the paths.
public struct ToolLocator: Sendable {
    let home: URL
    let applications: URL
    let binDirectories: [URL]

    public init(home: URL, applications: URL, binDirectories: [URL]) {
        self.home = home
        self.applications = applications
        self.binDirectories = binDirectories
    }

    public static var system: ToolLocator {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ToolLocator(
            home: home,
            applications: URL(fileURLWithPath: "/Applications"),
            binDirectories: [
                URL(fileURLWithPath: "/opt/homebrew/bin"),
                URL(fileURLWithPath: "/usr/local/bin"),
                home.appendingPathComponent(".local/bin"),
            ])
    }

    public func locate(_ id: ProviderID) -> URL? {
        switch id {
        case .claude: installed("claude") ?? claudeInApp()
        case .codex: installed("codex") ?? executable(applications.appendingPathComponent("ChatGPT.app/Contents/Resources/codex-cli/bin/codex"))
        case .antigravity: installed("agy")
        }
    }

    private func installed(_ name: String) -> URL? {
        binDirectories.lazy.compactMap { executable($0.appendingPathComponent(name)) }.first
    }

    private func claudeInApp() -> URL? {
        let base = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
        let versions = contents(base)
            .filter { $0.lastPathComponent.first?.isNumber == true }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
        for version in versions {
            for build in contents(version) {
                if let tool = executable(build.appendingPathComponent("claude.app/Contents/MacOS/claude")) { return tool }
            }
        }
        return nil
    }

    private func contents(_ directory: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().map { directory.appendingPathComponent($0) }
    }

    private func executable(_ url: URL) -> URL? {
        FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }
}
