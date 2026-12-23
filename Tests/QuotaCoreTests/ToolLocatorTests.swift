import Foundation
import Testing
@testable import QuotaCore

private struct Sandbox {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("quota-\(UUID().uuidString)")
    var home: URL { root.appendingPathComponent("home") }
    var apps: URL { root.appendingPathComponent("apps") }
    var bin: URL { root.appendingPathComponent("bin") }
    var locator: ToolLocator { ToolLocator(home: home, applications: apps, binDirectories: [bin]) }

    func tool(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
    func claude(_ version: String) -> URL {
        home.appendingPathComponent("Library/Application Support/Claude/claude-code/\(version)/abc/claude.app/Contents/MacOS/claude")
    }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@Test func claudeUsesNewestVersionByNumber() throws {
    let box = Sandbox(); defer { box.cleanUp() }
    try box.tool(box.claude("2.1.9")); try box.tool(box.claude("2.1.10")); try box.tool(box.claude("predownload-version"))
    #expect(box.locator.locate(.claude)?.path == box.claude("2.1.10").path)
}

@Test func claudePrefersSeparatelyInstalledTool() throws {
    let box = Sandbox(); defer { box.cleanUp() }
    let own = box.bin.appendingPathComponent("claude")
    try box.tool(box.claude("2.1.10")); try box.tool(own)
    #expect(box.locator.locate(.claude)?.path == own.path)
}

@Test func claudeFollowsAppUpdate() throws {
    let box = Sandbox(); defer { box.cleanUp() }
    let locator = box.locator
    try box.tool(box.claude("2.1.10"))
    _ = locator.locate(.claude)
    try FileManager.default.removeItem(at: box.home)
    try box.tool(box.claude("2.2.0"))
    #expect(locator.locate(.claude)?.path == box.claude("2.2.0").path)
}

@Test func codexComesFromChatGPTApp() throws {
    let box = Sandbox(); defer { box.cleanUp() }
    let codex = box.apps.appendingPathComponent("ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
    try box.tool(codex)
    #expect(box.locator.locate(.codex)?.path == codex.path)
}

@Test func agyComesFromBinDirectory() throws {
    let box = Sandbox(); defer { box.cleanUp() }
    let agy = box.bin.appendingPathComponent("agy")
    try box.tool(agy)
    #expect(box.locator.locate(.antigravity)?.path == agy.path)
}

@Test func missingToolsAreNil() {
    let box = Sandbox()
    for id in ProviderID.allCases { #expect(box.locator.locate(id) == nil) }
}
