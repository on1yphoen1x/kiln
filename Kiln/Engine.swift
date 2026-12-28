import AppKit

/// Wine plus the graphics layers, downloaded from this repo's engine-N
/// releases into Application Support. Kept out of the app bundle so app
/// updates stay small.
@MainActor
final class Engine: ObservableObject {
    struct Info: Decodable {
        let build: Int
        let wine: String
        let dxmt: String
        let dxvk: String
    }

    enum State: Equatable {
        case checking
        case needsRosetta
        case missing
        case downloading(Double)
        case unpacking
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .checking
    @Published private(set) var info: Info?
    @Published private(set) var updateBuild: Int?

    private let releasesURL = URL(string: "https://api.github.com/repos/on1yphoen1x/kiln/releases?per_page=30")!

    init() {
        Task { await refresh() }
    }

    var isReady: Bool { state == .ready }

    func refresh() async {
        guard Self.hasRosetta() else {
            state = .needsRosetta
            return
        }
        info = Self.installedInfo()
        state = info == nil ? .missing : .ready
        if let latest = try? await latestRelease(), let info, latest.build > info.build {
            updateBuild = latest.build
        } else {
            updateBuild = nil
        }
    }

    func installRosetta() async {
        let script = NSAppleScript(source: "do shell script \"/usr/sbin/softwareupdate --install-rosetta --agree-to-license\" with administrator privileges")
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if error != nil && !Self.hasRosetta() {
            state = .failed("Rosetta didn't install. Open Terminal and run: softwareupdate --install-rosetta")
            return
        }
        await refresh()
    }

    func install() async {
        do {
            state = .downloading(0)
            let release = try await latestRelease()
            let archive = Paths.downloads.appendingPathComponent("Engine.tar.xz")
            _ = try await Downloader.fetch(release.url, to: archive) { fraction in
                Task { @MainActor [weak self] in self?.state = .downloading(fraction) }
            }

            state = .unpacking
            let staging = Paths.support.appendingPathComponent("EngineNew", isDirectory: true)
            try? FileManager.default.removeItem(at: staging)
            try Paths.ensure(staging)
            try await Shell.run(URL(fileURLWithPath: "/usr/bin/tar"), ["-xJf", archive.path, "-C", staging.path])

            // Anything still running from the old engine would hold its files open.
            try? await Shell.run(URL(fileURLWithPath: "/usr/bin/pkill"), ["-f", Paths.engine.path], allowFailure: true)
            try? FileManager.default.removeItem(at: Paths.engine)
            try FileManager.default.moveItem(at: staging.appendingPathComponent("Engine"), to: Paths.engine)
            try? FileManager.default.removeItem(at: staging)
            try? FileManager.default.removeItem(at: archive)

            updateBuild = nil
            info = Self.installedInfo()
            state = info == nil ? .failed("The engine download was incomplete. Try again.") : .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private struct Release {
        let build: Int
        let url: URL
    }

    private func latestRelease() async throws -> Release {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let assets: [Asset]
        }

        var request = URLRequest(url: releasesURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await URLSession.shared.data(for: request)
        let releases = try JSONDecoder().decode([Payload].self, from: data)

        let engines = releases.compactMap { release -> Release? in
            guard release.tag_name.hasPrefix("engine-"),
                  let build = Int(release.tag_name.dropFirst("engine-".count)),
                  let asset = release.assets.first(where: { $0.name == "Engine.tar.xz" }) else { return nil }
            return Release(build: build, url: asset.browser_download_url)
        }
        guard let newest = engines.max(by: { $0.build < $1.build }) else {
            throw URLError(.fileDoesNotExist)
        }
        return newest
    }

    private static func installedInfo() -> Info? {
        let file = Paths.engine.appendingPathComponent("engine.json")
        guard FileManager.default.isExecutableFile(atPath: Paths.wine.path),
              let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Info.self, from: data)
    }

    private static func hasRosetta() -> Bool {
        #if arch(x86_64)
        return true
        #else
        return Shell.output(URL(fileURLWithPath: "/usr/bin/arch"), ["-x86_64", "/usr/bin/true"]) != nil
        #endif
    }
}
