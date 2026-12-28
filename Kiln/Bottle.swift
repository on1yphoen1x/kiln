import AppKit

enum Graphics: String, Codable, CaseIterable, Identifiable {
    case dxmt
    case dxvk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dxmt: "DXMT (Metal)"
        case .dxvk: "DXVK (Vulkan)"
        }
    }

    var detail: String {
        switch self {
        case .dxmt: "Translates DirectX 10 and 11 straight to Metal. Fastest for most games, including Unity games like Schedule I and Perfect Heist 2."
        case .dxvk: "Goes through Vulkan and MoltenVK. Try it if a game crashes or draws wrongly with DXMT."
        }
    }
}

struct BottleSettings: Codable, Equatable {
    var graphics: Graphics = .dxmt
    var esync = true
    var metalFXUpscaling = false
    var retinaMode = false
    var optionIsAlt = true
    var steamArguments = ""
    var verboseLogging = false
}

/// A Wine prefix with its own C: drive. Kiln keeps one, for Steam.
@MainActor
final class Bottle: ObservableObject {
    let url: URL

    @Published var settings: BottleSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            if settings.retinaMode != oldValue.retinaMode || settings.optionIsAlt != oldValue.optionIsAlt {
                Task { try? await applyRegistry() }
            }
        }
    }

    @Published private(set) var isCreated: Bool

    init(name: String) {
        let folder = Paths.bottles.appendingPathComponent(name, isDirectory: true)
        let file = folder.appendingPathComponent("Kiln.json")
        url = folder
        settings = (try? JSONDecoder().decode(BottleSettings.self, from: Data(contentsOf: file))) ?? BottleSettings()
        isCreated = FileManager.default.fileExists(atPath: folder.appendingPathComponent("prefix/system.reg").path)
    }

    var prefix: URL { url.appendingPathComponent("prefix", isDirectory: true) }
    var driveC: URL { prefix.appendingPathComponent("drive_c", isDirectory: true) }
    var log: URL { url.appendingPathComponent("Logs/Wine.log") }
    private var system32: URL { driveC.appendingPathComponent("windows/system32", isDirectory: true) }
    private var syswow64: URL { driveC.appendingPathComponent("windows/syswow64", isDirectory: true) }

    func environment() -> [String: String] {
        var overrides = ["winemenubuilder.exe=d"]
        if settings.graphics == .dxvk {
            let names = dxvkDLLs(for: "x86_64-windows").map { $0.deletingPathExtension().lastPathComponent }
            if !names.isEmpty { overrides.append(names.joined(separator: ",") + "=n,b") }
        }

        var environment = [
            "WINEPREFIX": prefix.path,
            "WINEDEBUG": settings.verboseLogging ? "fixme-all,err+all,warn+module" : "-all",
            "WINEDLLOVERRIDES": overrides.joined(separator: ";"),
            "WINEESYNC": settings.esync ? "1" : "0",
            "WINEMSYNC": settings.esync ? "1" : "0",
            "DYLD_FALLBACK_LIBRARY_PATH": "\(Paths.wineLib.path):/usr/lib",
            "MVK_CONFIG_RESUME_LOST_DEVICE": "1",
            "DXMT_LOG_LEVEL": settings.verboseLogging ? "info" : "none",
        ]
        if settings.metalFXUpscaling && settings.graphics == .dxmt {
            environment["DXMT_METALFX_SPATIAL_SWAPCHAIN"] = "1"
        }
        return environment
    }

    func create() async throws {
        try Paths.ensure(prefix)
        var environment = environment()
        // Skips the Mono and Gecko install prompts; nothing Steam needs uses them.
        environment["WINEDLLOVERRIDES"] = "mscoree,mshtml=;winemenubuilder.exe=d"
        try await Shell.run(Paths.wine, ["wineboot", "--init"], environment: environment, log: log)
        try await Shell.run(Paths.wineserver, ["-w"], environment: environment, log: log, allowFailure: true)
        try await registry([
            ["HKCU\\Software\\Wine", "Version", "win10"],
            ["HKCU\\Control Panel\\Mouse", "MouseSpeed", "0"],
            ["HKCU\\Control Panel\\Mouse", "MouseThreshold1", "0"],
            ["HKCU\\Control Panel\\Mouse", "MouseThreshold2", "0"],
        ])
        try await applyRegistry()
        isCreated = FileManager.default.fileExists(atPath: prefix.appendingPathComponent("system.reg").path)
        save()
    }

    func applyRegistry() async throws {
        guard isCreated || FileManager.default.fileExists(atPath: prefix.appendingPathComponent("system.reg").path) else { return }
        let alt = settings.optionIsAlt ? "y" : "n"
        try await registry([
            ["HKCU\\Software\\Wine\\Mac Driver", "RetinaMode", settings.retinaMode ? "y" : "n"],
            ["HKCU\\Software\\Wine\\Mac Driver", "LeftOptionIsAlt", alt],
            ["HKCU\\Software\\Wine\\Mac Driver", "RightOptionIsAlt", alt],
        ])
    }

    /// Wine only loads a builtin DLL that also has a copy in the bottle's
    /// system32, so DXMT's files are mirrored in. DXVK's go in as native DLLs
    /// and win through the override in `environment()`.
    func prepareGraphics() throws {
        let lib = Paths.wineLib.appendingPathComponent("wine", isDirectory: true)
        for (arch, folder) in [("x86_64-windows", system32), ("i386-windows", syswow64)] {
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            let list = Paths.engine.appendingPathComponent("dxmt/\(arch).txt")
            let names = ((try? String(contentsOf: list, encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init).filter { !$0.isEmpty }

            let sources: [URL]
            switch settings.graphics {
            case .dxmt:
                sources = names.map { lib.appendingPathComponent("\(arch)/\($0)") }
            case .dxvk:
                // winemetal.dll still has to resolve for anything else that loads it.
                sources = dxvkDLLs(for: arch) + names.filter { $0 == "winemetal.dll" }.map { lib.appendingPathComponent("\(arch)/\($0)") }
            }
            for source in sources where FileManager.default.fileExists(atPath: source.path) {
                try replace(folder.appendingPathComponent(source.lastPathComponent), with: source)
            }
        }
    }

    func run(_ arguments: [String]) async throws {
        try await Shell.run(Paths.wine, arguments, environment: environment(), log: log)
    }

    @discardableResult
    func launch(_ arguments: [String], onExit: (@Sendable (Int32) -> Void)? = nil) throws -> Process {
        try prepareGraphics()
        return try Shell.launch(Paths.wine, arguments, environment: environment(), log: log, onExit: onExit)
    }

    func runProgram(at file: URL) throws {
        try launch(["start", "/unix", file.path])
    }

    func stopEverything() async {
        try? await Shell.run(Paths.wineserver, ["-k"], environment: environment(), allowFailure: true)
    }

    func waitForExit() async {
        try? await Shell.run(Paths.wineserver, ["-w"], environment: environment(), allowFailure: true)
    }

    func delete() async throws {
        await stopEverything()
        try FileManager.default.removeItem(at: url)
        isCreated = false
    }

    func revealDriveC() {
        NSWorkspace.shared.activateFileViewerSelecting([driveC])
    }

    func openLog() {
        if !FileManager.default.fileExists(atPath: log.path) {
            try? Paths.ensure(log.deletingLastPathComponent())
            FileManager.default.createFile(atPath: log.path, contents: nil)
        }
        NSWorkspace.shared.open(log)
    }

    /// Maps a Windows path from Steam's config files to its place on the Mac.
    func macPath(forWindowsPath path: String) -> URL? {
        let parts = path.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true)
        guard let drive = parts.first, drive.count == 2, drive.hasSuffix(":") else { return nil }
        let device = prefix.appendingPathComponent("dosdevices/\(drive.lowercased())").resolvingSymlinksInPath()
        return parts.dropFirst().reduce(device) { $0.appendingPathComponent(String($1)) }
    }

    private func dxvkDLLs(for arch: String) -> [URL] {
        let folder = Paths.engine.appendingPathComponent("dxvk/\(arch)", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "dll" }
    }

    private func replace(_ destination: URL, with source: URL) throws {
        let manager = FileManager.default
        if manager.contentsEqual(atPath: destination.path, andPath: source.path) { return }
        try? manager.removeItem(at: destination)
        try manager.copyItem(at: source, to: destination)
    }

    private func registry(_ entries: [[String]]) async throws {
        for entry in entries {
            try await run(["reg", "add", entry[0], "/v", entry[1], "/t", "REG_SZ", "/d", entry[2], "/f"])
        }
    }

    private func save() {
        try? Paths.ensure(url)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: url.appendingPathComponent("Kiln.json"), options: .atomic)
    }
}
