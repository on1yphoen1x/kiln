import SwiftUI
import UniformTypeIdentifiers

@main
struct KilnApp: App {
    @StateObject private var engine = Engine()
    @StateObject private var updater = Updater()
    @StateObject private var bottle: Bottle
    @StateObject private var steam: Steam

    init() {
        let bottle = Bottle(name: "Steam")
        _bottle = StateObject(wrappedValue: bottle)
        _steam = StateObject(wrappedValue: Steam(bottle: bottle))
    }

    var body: some Scene {
        Window("Kiln", id: "main") {
            ContentView()
                .environmentObject(engine)
                .environmentObject(updater)
                .environmentObject(bottle)
                .environmentObject(steam)
        }
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await updater.check() }
                }
            }
            CommandMenu("Bottle") {
                Button("Run Windows Program…") { chooseProgram(bottle: bottle) }
                    .keyboardShortcut("o")
                    .disabled(!bottle.isCreated || !engine.isReady)
                Button("Show C: Drive in Finder") { bottle.revealDriveC() }
                    .disabled(!bottle.isCreated)
                Button("Open Wine Log") { bottle.openLog() }
                Divider()
                Button("Stop Everything") { Task { await steam.forceStop() } }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                    .disabled(!engine.isReady)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(engine)
                .environmentObject(updater)
                .environmentObject(bottle)
                .environmentObject(steam)
        }
    }
}

@MainActor
func chooseProgram(bottle: Bottle) {
    let panel = NSOpenPanel()
    panel.title = "Choose a Windows program"
    panel.allowedContentTypes = [UTType(filenameExtension: "exe"), UTType(filenameExtension: "msi")].compactMap { $0 }
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let file = panel.url else { return }
    try? bottle.runProgram(at: file)
}
