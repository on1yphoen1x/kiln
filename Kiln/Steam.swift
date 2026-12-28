import AppKit

struct Game: Identifiable, Equatable {
    let id: Int
    let name: String
    let folder: URL
    let isInstalled: Bool

    var headerURL: URL {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/header.jpg")!
    }
}

/// Windows Steam inside the bottle: installing it, keeping the window fix in
/// place, reading the library and launching games through it.
@MainActor
final class Steam: ObservableObject {
    enum Activity: Equatable {
        case idle
        case creatingBottle
        case downloadingInstaller
        case installing
        case starting
        case stopping
    }

    @Published private(set) var activity: Activity = .idle
    @Published private(set) var isInstalled = false
    @Published private(set) var isRunning = false
    @Published private(set) var games: [Game] = []
    @Published private(set) var runningGameIDs: Set<Int> = []
    @Published var errorMessage: String?

    let bottle: Bottle
    private var monitor: Timer?

    private static let installerURL = URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!

    // Steamworks Common Redistributables and the Proton/runtime tools aren't games.
    private static let hiddenApps: Set<Int> = [228980, 1070560, 1391110, 1628350, 1493710]

    init(bottle: Bottle) {
        self.bottle = bottle
        refresh()
        monitor = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var folder: URL? {
        [
            bottle.driveC.appendingPathComponent("Program Files (x86)/Steam", isDirectory: true),
            bottle.driveC.appendingPathComponent("Program Files/Steam", isDirectory: true),
        ].first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("steam.exe").path) }
    }

    func setUp() async {
        errorMessage = nil
        do {
            if !bottle.isCreated {
                activity = .creatingBottle
                try await bottle.create()
            }
            if folder == nil {
                activity = .downloadingInstaller
                let installer = Paths.downloads.appendingPathComponent("SteamSetup.exe")
                _ = try await Downloader.fetch(Self.installerURL, to: installer) { _ in }

                activity = .installing
                // The silent installer writes Steam within a minute or two but
                // never exits on its own under Wine, so wait for the files instead.
                try bottle.launch([installer.path, "/S"])
                var waited = 0
                while folder == nil && waited < 600 {
                    try await Task.sleep(for: .seconds(3))
                    waited += 3
                }
                try await Task.sleep(for: .seconds(10))
                await bottle.stopEverything()
                try? FileManager.default.removeItem(at: installer)
            }
            activity = .idle
            refresh()
            if folder == nil {
                errorMessage = "Steam's installer finished but Steam isn't in the bottle. Open the log for details."
            }
        } catch {
            activity = .idle
            errorMessage = error.localizedDescription
        }
    }

    func open() {
        launch([])
    }

    func play(_ game: Game) {
        launch(["-applaunch", String(game.id)])
    }

    func quit() async {
        guard let folder else { return }
        activity = .stopping
        try? await bottle.run([folder.appendingPathComponent("steam.exe").path, "-shutdown"])
        try? await Task.sleep(for: .seconds(8))
        if isSteamProcessRunning() {
            await bottle.stopEverything()
        }
        activity = .idle
        refresh()
    }

    func forceStop() async {
        activity = .stopping
        await bottle.stopEverything()
        activity = .idle
        refresh()
    }

    func refresh() {
        isInstalled = folder != nil
        let processes = Shell.output(URL(fileURLWithPath: "/bin/ps"), ["-axo", "command"]) ?? ""
        isRunning = isSteamProcessRunning(in: processes)
        let library = loadLibrary()
        if library != games { games = library }
        runningGameIDs = Set(games.filter { game in
            let name = game.folder.lastPathComponent
            return processes.contains("common\\\(name)\\") || processes.contains("common/\(name)/")
        }.map(\.id))
        if isRunning { installWindowFixIfNeeded() }
    }

    private func launch(_ extra: [String]) {
        guard let folder else { return }
        errorMessage = nil
        installWindowFixIfNeeded()
        let arguments = [folder.appendingPathComponent("steam.exe").path, "-noverifyfiles"]
            + bottle.settings.steamArguments.split(separator: " ").map(String.init)
            + extra
        do {
            activity = isRunning ? .idle : .starting
            try bottle.launch(arguments)
            Task {
                try? await Task.sleep(for: .seconds(4))
                if activity == .starting { activity = .idle }
            }
        } catch {
            activity = .idle
            errorMessage = error.localizedDescription
        }
    }

    private func isSteamProcessRunning(in processes: String? = nil) -> Bool {
        let list = processes ?? Shell.output(URL(fileURLWithPath: "/bin/ps"), ["-axo", "command"]) ?? ""
        return list.split(separator: "\n").contains { $0.lowercased().contains("\\steam\\steam.exe") }
    }

    /// Steam's Chromium UI draws a black window under Wine on macOS unless its
    /// GPU work runs in-process. Each helper is swapped for a small wrapper
    /// that adds the flags. Steam updates put the real helper back, so this
    /// runs before every launch and while Steam is open.
    private func installWindowFixIfNeeded() {
        guard let folder else { return }
        let wrapper = Paths.engine.appendingPathComponent("steamwebhelper.exe")
        let manager = FileManager.default
        guard manager.fileExists(atPath: wrapper.path) else { return }

        let cef = folder.appendingPathComponent("bin/cef", isDirectory: true)
        let builds = ((try? manager.contentsOfDirectory(at: cef, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("cef.win") }

        for build in builds {
            let helper = build.appendingPathComponent("steamwebhelper.exe")
            let real = build.appendingPathComponent("steamwebhelper_real.exe")
            guard manager.fileExists(atPath: helper.path),
                  !manager.contentsEqual(atPath: helper.path, andPath: wrapper.path) else { continue }

            // The real helper is several megabytes and the wrapper is tiny, so
            // a small file here is an older wrapper, not Steam's helper.
            let size = (try? manager.attributesOfItem(atPath: helper.path)[.size] as? Int) ?? 0
            do {
                if size > 1_000_000 {
                    try? manager.removeItem(at: real)
                    try manager.moveItem(at: helper, to: real)
                } else {
                    try manager.removeItem(at: helper)
                }
                guard manager.fileExists(atPath: real.path) else { continue }
                try manager.copyItem(at: wrapper, to: helper)
            } catch {
                errorMessage = "Couldn't apply the Steam window fix: \(error.localizedDescription)"
            }
        }
    }

    private func loadLibrary() -> [Game] {
        guard let folder else { return [] }
        var libraries = [folder.appendingPathComponent("steamapps", isDirectory: true)]
        let index = folder.appendingPathComponent("steamapps/libraryfolders.vdf")
        if let root = VDF.parse(index), let entries = root["libraryfolders"]?.entries {
            for (_, entry) in entries {
                if let path = entry["path"]?.text, let url = bottle.macPath(forWindowsPath: path) {
                    libraries.append(url.appendingPathComponent("steamapps", isDirectory: true))
                }
            }
        }

        var seen = Set<Int>()
        var games: [Game] = []
        for library in libraries {
            let manifests = ((try? FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("appmanifest_") && $0.pathExtension == "acf" }
            for manifest in manifests {
                guard let state = VDF.parse(manifest)?["AppState"],
                      let id = state["appid"]?.text.flatMap({ Int($0) }),
                      let name = state["name"]?.text,
                      let directory = state["installdir"]?.text,
                      !Self.hiddenApps.contains(id),
                      !name.hasPrefix("Steamworks"),
                      seen.insert(id).inserted else { continue }
                // StateFlags 4 means fully installed; anything else is mid-download or update.
                let flags = Int(state["StateFlags"]?.text ?? "") ?? 0
                games.append(Game(
                    id: id,
                    name: name,
                    folder: library.appendingPathComponent("common/\(directory)", isDirectory: true),
                    isInstalled: flags & 4 != 0
                ))
            }
        }
        return games.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
