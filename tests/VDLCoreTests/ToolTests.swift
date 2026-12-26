import Foundation
import Testing
@testable import VDLCore

/// A fake VDL.app with a bundled yt-dlp and deno, an Application Support
/// folder, and a fake yt-dlp GitHub release served from file:// URLs.
struct ToolFixture {
    let root: URL
    var app: URL { root.appendingPathComponent("VDL.app") }
    var support: URL { root.appendingPathComponent("support") }
    var release: URL { root.appendingPathComponent("release") }

    init(ytDlp: String = "2026.10.26", deno: String = "2.0.0") throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("vdl-tools-" + UUID().uuidString)
        let fm = FileManager.default
        let resources = app.appendingPathComponent("Contents/Resources")
        try fm.createDirectory(at: resources.appendingPathComponent("yt-dlp/_internal"), withIntermediateDirectories: true)
        try fm.createDirectory(at: app.appendingPathComponent("Contents/Helpers"), withIntermediateDirectories: true)
        try Self.script(resources.appendingPathComponent("yt-dlp/yt-dlp_macos"), "echo \(ytDlp)")
        try fm.copyItem(at: stubDir.appendingPathComponent("deno"), to: app.appendingPathComponent("Contents/Helpers/deno"))
        try Self.write(app.appendingPathComponent("Contents/Helpers/ffmpeg"), "#!/bin/sh\n", executable: true)
        try Self.write(resources.appendingPathComponent("tool-versions.json"),
                       #"{"yt-dlp": "\#(ytDlp)", "deno": "\#(deno)", "ffmpeg": "9.0.2"}"#)
    }

    var locator: ToolLocator { ToolLocator(appBundle: app, support: support) }

    func updater() -> ToolUpdater {
        var u = ToolUpdater(locator: locator)
        u.ytDlpRelease = release.appendingPathComponent("latest.json")
        u.denoLatest = release.appendingPathComponent("deno-latest.txt")
        u.verifyDeno = { _ in true }
        u.environment = ["PATH": "/usr/bin:/bin"]
        return u
    }

    /// A release whose zip holds a yt-dlp_macos printing `prints` (default: the tag).
    func publish(_ tag: String, prints: String? = nil, exit: Int = 0, badChecksum: Bool = false) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: release)
        let pkg = root.appendingPathComponent("pkg-" + UUID().uuidString)
        try fm.createDirectory(at: pkg.appendingPathComponent("_internal"), withIntermediateDirectories: true)
        try Self.script(pkg.appendingPathComponent("yt-dlp_macos"), "echo \(prints ?? tag); exit \(exit)")
        try Self.write(pkg.appendingPathComponent("_internal/base_library.zip"), "data")
        try fm.createDirectory(at: release, withIntermediateDirectories: true)
        let zip = release.appendingPathComponent("yt-dlp_macos.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", pkg.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        let sum = badChecksum ? String(repeating: "0", count: 64) : try ToolUpdater.sha256(of: zip)
        try Self.write(release.appendingPathComponent("SHA2-256SUMS"),
                       "\(String(repeating: "a", count: 64))  yt-dlp_macos\n\(sum)  yt-dlp_macos.zip\n")
        let json = """
        {"tag_name": "\(tag)", "assets": [
          {"name": "yt-dlp_macos", "browser_download_url": "\(release.appendingPathComponent("nope").absoluteString)"},
          {"name": "yt-dlp_macos.zip", "browser_download_url": "\(zip.absoluteString)"},
          {"name": "SHA2-256SUMS", "browser_download_url": "\(release.appendingPathComponent("SHA2-256SUMS").absoluteString)"}]}
        """
        try Self.write(release.appendingPathComponent("latest.json"), json)
    }

    func publishDeno(_ version: String) throws {
        try FileManager.default.createDirectory(at: release, withIntermediateDirectories: true)
        try Self.write(release.appendingPathComponent("deno-latest.txt"), "v\(version)\n")
    }

    /// Version folders under bin/<tool>, without `current` and staging leftovers.
    func versions(_ tool: String) -> [String] {
        let dir = support.appendingPathComponent("bin/\(tool)")
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != "current" }.sorted()
    }

    static func script(_ url: URL, _ body: String) throws {
        try write(url, "#!/bin/sh\n\(body)\n", executable: true)
    }

    static func write(_ url: URL, _ text: String, executable: Bool = false) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if executable { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
    }
}

struct ToolLocatorTests {
    @Test func insideTheAppUsesTheBundledTools() throws {
        let f = try ToolFixture()
        let yt = try #require(f.locator.ytDlp())
        #expect(yt.source == .bundled)
        #expect(yt.version == "2026.10.26")
        #expect(yt.url.path.hasSuffix("Contents/Resources/yt-dlp/yt-dlp_macos"))
        #expect(f.locator.deno()?.source == .bundled)
        #expect(f.locator.ffmpeg()?.url.lastPathComponent == "ffmpeg")
    }

    @Test func aCustomFolderReplacesEverything() throws {
        let f = try ToolFixture()
        var l = f.locator
        l.custom = f.root.appendingPathComponent("empty")
        #expect(l.ytDlp() == nil)
        l.custom = stubDir
        #expect(l.ytDlp()?.source == .custom)
    }

    @Test func developmentFolderComesFirst() throws {
        let f = try ToolFixture()
        var l = f.locator
        l.development = stubDir
        #expect(l.ytDlp()?.url == stubYtDlp)
        #expect(l.ytDlp()?.source == .development)
        // ffmpeg isn't in tests/stub: falls through to the app's.
        #expect(l.ffmpeg()?.source == .bundled)
    }

    @Test func outsideTheAppUpdatedCopiesAreIgnored() async throws {
        let f = try ToolFixture()
        try f.publish("2026.12.12")
        _ = try await f.updater().updateYtDlp()
        let repo = ToolLocator(support: f.support, systemDirectories: [stubDir])
        #expect(repo.ytDlp()?.source == .system)
    }

    @Test func parsesToolVersionLines() {
        #expect(ToolVersion.parse("2026.12.12", tool: "yt-dlp") == "2026.12.12")
        #expect(ToolVersion.parse("deno 2.9.10 (stable, release, aarch64-apple-darwin)", tool: "deno") == "2.9.10")
        #expect(ToolVersion.parse("ffmpeg version 9.0.2 Copyright (c) 2000-2026", tool: "ffmpeg") == "9.0.2")
        #expect(ToolVersion.parse("ffmpeg version 9.0.2-tessus Copyright", tool: "ffmpeg") == "9.0.2-tessus")
    }

    @Test func detectsDav1d() {
        let ours = " V....D libdav1d             dav1d AV1 decoder by VideoLAN (codec av1)\n V....D av1                  Alliance for Open Media AV1"
        #expect(FFmpegFeatures.hasDav1d(decoders: ours))
        #expect(!FFmpegFeatures.hasDav1d(decoders: " V....D av1                  Alliance for Open Media AV1"))
    }

    @Test func versionsCompareByNumber() {
        #expect(ToolVersion.isNewer("2026.12.12", than: "2026.10.26"))
        #expect(ToolVersion.isNewer("2026.12.12.1", than: "2026.12.12"))
        #expect(!ToolVersion.isNewer("2026.12.12", than: "2026.12.12"))
        #expect(ToolVersion.isNewer("v2.9.10", than: "2.9.9"))
        #expect(!ToolVersion.isNewer("2.9.9", than: "2.10.0"))
    }
}

struct ToolUpdaterTests {
    @Test func updatesYtDlpAndSwitchesToIt() async throws {
        let f = try ToolFixture()
        try f.publish("2026.12.12")
        #expect(try await f.updater().updateYtDlp() == .updated(from: "2026.10.26", to: "2026.12.12"))
        let yt = try #require(f.locator.ytDlp())
        #expect(yt.source == .updated)
        #expect(yt.version == "2026.12.12")
        #expect(yt.url.path.hasSuffix("bin/yt-dlp/2026.12.12/yt-dlp_macos"))  // resolved, not via `current`
        #expect(FileManager.default.fileExists(atPath: yt.url.deletingLastPathComponent()
            .appendingPathComponent("_internal/base_library.zip").path))
        #expect(f.versions("yt-dlp") == ["2026.12.12"])  // no staging left behind
    }

    @Test func upToDateDownloadsNothing() async throws {
        let f = try ToolFixture(ytDlp: "2026.12.12")
        try f.publish("2026.12.12")
        #expect(try await f.updater().updateYtDlp() == .upToDate("2026.12.12"))
        #expect(f.versions("yt-dlp").isEmpty)
    }

    @Test func aChecksumMismatchIsNotInstalled() async throws {
        let f = try ToolFixture()
        try f.publish("2026.12.12", badChecksum: true)
        await #expect(throws: ToolUpdateError.checksumMismatch("yt-dlp 2026.12.12")) { try await f.updater().updateYtDlp() }
        #expect(f.locator.ytDlp()?.source == .bundled)
        #expect(f.versions("yt-dlp").isEmpty)
    }

    @Test func aCopyThatFailsItsCheckIsNotInstalled() async throws {
        let f = try ToolFixture()
        try f.publish("2026.12.12", prints: "Traceback", exit: 1)
        await #expect(throws: ToolUpdateError.self) { try await f.updater().updateYtDlp() }
        try f.publish("2026.12.12", prints: "2026.01.01")  // runs, but isn't the release it claims
        await #expect(throws: ToolUpdateError.self) { try await f.updater().updateYtDlp() }
        #expect(f.locator.ytDlp()?.source == .bundled)
        #expect(f.versions("yt-dlp").isEmpty)
    }

    @Test func aBrokenReleaseIsReported() async throws {
        let f = try ToolFixture()
        try FileManager.default.createDirectory(at: f.release, withIntermediateDirectories: true)
        try ToolFixture.write(f.release.appendingPathComponent("latest.json"), "<html>rate limited</html>")
        await #expect(throws: ToolUpdateError.self) { try await f.updater().updateYtDlp() }
        try ToolFixture.write(f.release.appendingPathComponent("latest.json"), #"{"tag_name": "2026.12.12", "assets": []}"#)
        await #expect(throws: ToolUpdateError.badRelease("yt-dlp's release 2026.12.12 has no macOS folder build.")) {
            try await f.updater().updateYtDlp()
        }
    }

    @Test func keepsOnlyThePreviousVersion() async throws {
        let f = try ToolFixture()
        for tag in ["2026.11.01", "2026.11.15", "2026.12.12"] {
            try f.publish(tag)
            let before = f.locator.ytDlp()?.version
            #expect(try await f.updater().updateYtDlp() == .updated(from: before, to: tag))
        }
        #expect(f.versions("yt-dlp") == ["2026.11.15", "2026.12.12"])
        #expect(f.locator.ytDlp()?.version == "2026.12.12")
    }

    @Test func aNewerBundledCopyWinsAfterAnAppUpdate() async throws {
        let old = try ToolFixture()
        try old.publish("2026.11.01")
        _ = try await old.updater().updateYtDlp()
        // The app is replaced by one bundling a newer yt-dlp; the old copy is still in support.
        try ToolFixture.write(old.app.appendingPathComponent("Contents/Resources/tool-versions.json"),
                              #"{"yt-dlp": "2026.12.12", "deno": "2.0.0"}"#)
        #expect(old.locator.ytDlp()?.source == .bundled)
        #expect(old.locator.ytDlp()?.version == "2026.12.12")
    }

    @Test func updatesDeno() async throws {
        let f = try ToolFixture()
        try f.publishDeno("2.1.0")
        #expect(try await f.updater().updateDeno() == .updated(from: "2.0.0", to: "2.1.0"))
        let deno = try #require(f.locator.deno())
        #expect(deno.source == .updated)
        #expect(deno.url.path.hasSuffix("bin/deno/2.1.0/deno"))
        try f.publishDeno("2.1.0")
        #expect(try await f.updater().updateDeno() == .upToDate("2.1.0"))
    }

    @Test func denoNotSignedByDenoIsNotInstalled() async throws {
        let f = try ToolFixture()
        try f.publishDeno("2.1.0")
        var u = f.updater()
        u.verifyDeno = { _ in false }
        await #expect(throws: ToolUpdateError.notSignedByDeno) { try await u.updateDeno() }
        #expect(f.locator.deno()?.source == .bundled)
        #expect(f.versions("deno").isEmpty)
    }

    @Test func aFailedDenoUpgradeIsReported() async throws {
        let f = try ToolFixture()
        try f.publishDeno("2.1.0")
        var u = f.updater()
        u.environment = ["PATH": "/usr/bin:/bin", "STUB_DENO_FAIL": "network unreachable"]
        await #expect(throws: ToolUpdateError.network("deno upgrade failed: error: network unreachable")) {
            try await u.updateDeno()
        }
    }

    @Test func stubToolsAreNotSignedByDeno() {
        #expect(!ToolUpdater.isSignedByDeno(stubDir.appendingPathComponent("deno")))
        #expect(!ToolUpdater.isSignedByDeno(URL(fileURLWithPath: "/bin/ls")))  // Apple's, not Deno's
    }

    @Test func resetGoesBackToTheBundledTools() async throws {
        let f = try ToolFixture()
        try f.publish("2026.12.12")
        try f.publishDeno("2.1.0")
        _ = try await f.updater().updateYtDlp()
        _ = try await f.updater().updateDeno()
        try f.updater().reset()
        #expect(f.locator.ytDlp()?.source == .bundled)
        #expect(f.locator.deno()?.source == .bundled)
    }

    @Test func onlyInTheApp() async throws {
        let f = try ToolFixture()
        var u = f.updater()
        u.locator.appBundle = nil
        await #expect(throws: ToolUpdateError.notInApp) { try await u.updateYtDlp() }
    }

    @Test func dailyCheck() {
        let now = Date()
        #expect(ToolUpdater.isDue(lastCheck: nil, now: now))
        #expect(!ToolUpdater.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(ToolUpdater.isDue(lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
        #expect(ToolUpdater.isDue(lastCheck: now.addingTimeInterval(3600), now: now))  // clock went back
    }

    @Test func readsChecksumFiles() {
        let sums = "abc  yt-dlp_macos\nDEF *yt-dlp_macos.zip\n"
        #expect(ToolUpdater.checksum(for: "yt-dlp_macos.zip", in: sums) == "def")
        #expect(ToolUpdater.checksum(for: "yt-dlp.exe", in: sums) == nil)
    }
}
