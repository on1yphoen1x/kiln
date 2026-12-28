import Foundation

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Kiln", isDirectory: true)
    }()

    static let engine = support.appendingPathComponent("Engine", isDirectory: true)
    static let bottles = support.appendingPathComponent("Bottles", isDirectory: true)
    static let downloads = support.appendingPathComponent("Downloads", isDirectory: true)

    static var wine: URL { engine.appendingPathComponent("wine/bin/wine") }
    static var wineserver: URL { engine.appendingPathComponent("wine/bin/wineserver") }
    static var wineLib: URL { engine.appendingPathComponent("wine/lib") }

    static func ensure(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
