import CryptoKit
import Foundation
import Security

/// Keeps the app's yt-dlp and deno current between app releases.
///
/// New versions go to Application Support (ToolLocator.managedBin) as
/// bin/<tool>/<version>/, and bin/<tool>/current is switched to one only after
/// it has been checked, so a bad download never replaces a working copy. The
/// previous version is kept; older ones are deleted. The copies inside VDL.app
/// are never touched (that would break its signature).
///
/// Only each project's official release source is used:
/// - yt-dlp: its folder build (`yt-dlp_macos.zip`) from the latest GitHub
///   release, checked against the release's SHA2-256SUMS. That's the same check
///   `yt-dlp -U` makes; the folder build can't run `yt-dlp -U` itself, and the
///   single-file build that can takes 8.5 s to start (plans/distribution.md).
/// - deno: `deno upgrade` (from dl.deno.land), written to a staging folder,
///   then checked to be signed by Deno's Apple team.
public struct ToolUpdater: Sendable {
    public enum Outcome: Equatable, Sendable {
        case upToDate(String)
        case updated(from: String?, to: String)
    }

    public var locator: ToolLocator
    public var ytDlpRelease = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
    /// "v2.9.10": what `deno upgrade` itself checks.
    public var denoLatest = URL(string: "https://dl.deno.land/release-latest.txt")!
    /// Whether a downloaded deno is signed by Deno. Replaced in tests, whose
    /// stub tools aren't signed.
    public var verifyDeno: @Sendable (URL) -> Bool = { ToolUpdater.isSignedByDeno($0) }
    /// Replaces the inherited environment for the tools run here (tests).
    public var environment: [String: String]?

    public init(locator: ToolLocator) {
        self.locator = locator
    }

    /// Deno Land Inc's Apple Developer ID team.
    public static let denoTeam = "2H4KBF436B"

    // MARK: yt-dlp

    public func updateYtDlp() async throws -> Outcome {
        guard locator.appBundle != nil else { throw ToolUpdateError.notInApp }
        let current = try await version(of: locator.ytDlp())
        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: try await fetch(ytDlpRelease))
        } catch let error as ToolUpdateError {
            throw error
        } catch {
            throw ToolUpdateError.badRelease("yt-dlp's release information couldn't be read.")
        }
        let latest = release.tag_name
        if let current, !ToolVersion.isNewer(latest, than: current) { return .upToDate(current) }
        guard let zip = release.asset("yt-dlp_macos.zip"), let sums = release.asset("SHA2-256SUMS") else {
            throw ToolUpdateError.badRelease("yt-dlp's release \(latest) has no macOS folder build.")
        }

        let stage = try makeStage("yt-dlp")
        defer { try? FileManager.default.removeItem(at: stage) }
        let archive = stage.appendingPathComponent("yt-dlp_macos.zip")
        try await download(zip, to: archive)
        let expected = Self.checksum(for: "yt-dlp_macos.zip", in: String(decoding: try await fetch(sums), as: UTF8.self))
        guard let expected, try Self.sha256(of: archive) == expected else {
            throw ToolUpdateError.checksumMismatch("yt-dlp \(latest)")
        }
        let unpacked = stage.appendingPathComponent("unpacked")
        guard try await run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", archive.path, unpacked.path]).status == 0,
              FileManager.default.isExecutableFile(atPath: unpacked.appendingPathComponent("yt-dlp_macos").path) else {
            throw ToolUpdateError.badArchive("yt-dlp \(latest)")
        }
        let reported = try await firstLine(unpacked.appendingPathComponent("yt-dlp_macos"), ["--version"])
        guard let reported, Self.same(reported, latest) else {
            throw ToolUpdateError.checkFailed("yt-dlp \(latest) reported \(reported ?? "nothing") for --version")
        }
        try install(unpacked, tool: "yt-dlp", version: latest)
        return .updated(from: current, to: latest)
    }

    // MARK: deno

    public func updateDeno() async throws -> Outcome {
        guard locator.appBundle != nil else { throw ToolUpdateError.notInApp }
        guard let tool = locator.deno() else { throw ToolUpdateError.checkFailed("no deno to update") }
        let current = try await version(of: tool)
        let text = String(decoding: try await fetch(denoLatest), as: UTF8.self)
        let latest = text.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/^v/, with: "")
        guard !ToolVersion.numbers(latest).isEmpty else {
            throw ToolUpdateError.badRelease("deno's latest version couldn't be read.")
        }
        if let current, !ToolVersion.isNewer(latest, than: current) { return .upToDate(current) }

        let stage = try makeStage("deno")
        defer { try? FileManager.default.removeItem(at: stage) }
        let folder = stage.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let new = folder.appendingPathComponent("deno")
        let result = try await run(tool.url, ["upgrade", "--output", new.path, "--version", latest])
        guard result.status == 0, FileManager.default.isExecutableFile(atPath: new.path) else {
            throw ToolUpdateError.network("deno upgrade failed: \(Sites.errorSummary(result.stderr))")
        }
        guard verifyDeno(new) else { throw ToolUpdateError.notSignedByDeno }
        let reported = try await firstLine(new, ["--version"]).map(Self.denoVersion)
        guard let reported, Self.same(reported, latest) else {
            throw ToolUpdateError.checkFailed("deno \(latest) reported \(reported ?? "nothing") for --version")
        }
        try install(folder, tool: "deno", version: latest)
        return .updated(from: current, to: latest)
    }

    // MARK: Resetting

    /// Deletes the updated copies, so the ones inside the app are used again.
    public func reset() throws {
        let fm = FileManager.default
        for tool in ["yt-dlp", "deno"] {
            let dir = locator.managedBin.appendingPathComponent(tool)
            if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        }
    }

    /// Whether the daily check is due.
    public static func isDue(lastCheck: Date?, now: Date = Date(), interval: TimeInterval = 24 * 3600) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval || now < lastCheck
    }

    // MARK: Installing

    private func makeStage(_ tool: String) throws -> URL {
        let dir = locator.managedBin.appendingPathComponent(tool).appendingPathComponent(".staging-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Moves a checked folder to bin/<tool>/<version>, points `current` at it,
    /// and deletes every other version but the one it replaced.
    func install(_ folder: URL, tool: String, version: String) throws {
        let fm = FileManager.default
        let dir = locator.managedBin.appendingPathComponent(tool)
        let link = dir.appendingPathComponent("current")
        let previous = try? fm.destinationOfSymbolicLink(atPath: link.path)
        let dest = dir.appendingPathComponent(version)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: folder, to: dest)
        // A new link, renamed over the old one: `current` is never missing.
        let temp = dir.appendingPathComponent(".current-" + UUID().uuidString)
        try fm.createSymbolicLink(atPath: temp.path, withDestinationPath: version)
        guard rename(temp.path, link.path) == 0 else {
            try? fm.removeItem(at: temp)
            throw ToolUpdateError.checkFailed("couldn't switch \(tool) to \(version)")
        }
        let keep: Set<String> = [version, previous].compactMap { $0 }.reduce(into: ["current"]) { $0.insert($1) }
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !name.hasPrefix(".") && !keep.contains(name) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    // MARK: Checks

    /// "<hex>  yt-dlp_macos.zip" lines, as in yt-dlp's SHA2-256SUMS.
    static func checksum(for name: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count == 2, parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "*")) == name {
                return parts[0].lowercased()
            }
        }
        return nil
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Signed by Deno's Apple Developer ID, and the signature is intact.
    public static func isSignedByDeno(_ file: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(denoTeam)\"" as CFString
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
    }

    /// "deno 2.9.10 (stable, release, aarch64-apple-darwin)" -> "2.9.10"
    static func denoVersion(_ line: String) -> String {
        line.split(separator: " ").dropFirst().first.map(String.init) ?? line
    }

    static func same(_ a: String, _ b: String) -> Bool {
        ToolVersion.numbers(a) == ToolVersion.numbers(b)
    }

    /// The tool's version: known from where it was found, or asked for.
    func version(of tool: LocatedTool?) async throws -> String? {
        guard let tool else { return nil }
        if let v = tool.version { return v }
        let line = try await firstLine(tool.url, ["--version"])
        return tool.url.lastPathComponent == "deno" ? line.map(Self.denoVersion) : line
    }

    // MARK: Network and processes

    private func fetch(_ url: URL) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: Self.request(url))
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw ToolUpdateError.network("\(url.host ?? url.path) answered \(http.statusCode)")
            }
            return data
        } catch let error as ToolUpdateError {
            throw error
        } catch {
            throw ToolUpdateError.network(error.localizedDescription)
        }
    }

    private func download(_ url: URL, to dest: URL) async throws {
        do {
            let (temp, response) = try await URLSession.shared.download(for: Self.request(url))
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw ToolUpdateError.network("\(url.host ?? url.path) answered \(http.statusCode)")
            }
            try FileManager.default.moveItem(at: temp, to: dest)
        } catch let error as ToolUpdateError {
            throw error
        } catch {
            throw ToolUpdateError.network(error.localizedDescription)
        }
    }

    private static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 60)
        r.setValue("VDL", forHTTPHeaderField: "User-Agent")
        if url.host == "api.github.com" { r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
        return r
    }

    private func run(_ tool: URL, _ args: [String]) async throws -> (status: Int32, stdout: [String], stderr: String) {
        let lines = LockedArray<String>()
        let result = try await YtDlpProcess(executable: tool, environment: environment).run(args) { stream, line in
            if stream == .stdout { lines.append(line) }
        }
        return (result.status, lines.values, result.stderr)
    }

    private func firstLine(_ tool: URL, _ args: [String]) async throws -> String? {
        let r = try await run(tool, args)
        guard r.status == 0 else { return nil }
        return r.stdout.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?
            .trimmingCharacters(in: .whitespaces)
    }

    // GitHub's release JSON, trimmed.
    struct Release: Decodable {
        struct Asset: Decodable {
            var name: String
            var browser_download_url: URL
        }
        var tag_name: String
        var assets: [Asset]

        func asset(_ name: String) -> URL? { assets.first { $0.name == name }?.browser_download_url }
    }
}

public enum ToolUpdateError: Error, Equatable, LocalizedError {
    case notInApp
    case network(String)
    case badRelease(String)
    case checksumMismatch(String)
    case badArchive(String)
    case checkFailed(String)
    case notSignedByDeno

    public var errorDescription: String? {
        switch self {
        case .notInApp: return "Tools are only updated in VDL.app."
        case .network(let m): return "Couldn't download the update: \(m)"
        case .badRelease(let m): return m
        case .checksumMismatch(let what): return "\(what) didn't match its published checksum, so it wasn't installed."
        case .badArchive(let what): return "\(what) couldn't be unpacked."
        case .checkFailed(let m): return "The new version failed its check (\(m)), so it wasn't installed."
        case .notSignedByDeno: return "The downloaded deno isn't signed by Deno, so it wasn't installed."
        }
    }
}
