import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GraphicsSettings()
                .tabItem { Label("Games", systemImage: "gamecontroller") }
            BottleSettingsPage()
                .tabItem { Label("Bottle", systemImage: "externaldrive") }
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520)
    }
}

private struct GraphicsSettings: View {
    @EnvironmentObject private var bottle: Bottle

    var body: some View {
        Form {
            Section {
                Picker("Graphics", selection: $bottle.settings.graphics) {
                    ForEach(Graphics.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Text(bottle.settings.graphics.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("MetalFX upscaling", isOn: $bottle.settings.metalFXUpscaling)
                    .disabled(bottle.settings.graphics != .dxmt)
                Text("Renders the game smaller and upscales it with Apple's MetalFX. Higher frame rate, slightly softer picture. DXMT only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Retina resolution", isOn: $bottle.settings.retinaMode)
                Text("Lets games run at your display's full Retina resolution. Sharper, but about four times the work. Leave it off unless you have frame rate to spare.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("ESync", isOn: $bottle.settings.esync)
                Text("Faster thread syncing for most games. Turn it off only if a game hangs while loading.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Option key acts as Alt", isOn: $bottle.settings.optionIsAlt)
            }

            Section {
                TextField("Extra Steam options", text: $bottle.settings.steamArguments, prompt: Text("For example -silent"))
                Text("Changes apply the next time Steam starts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct BottleSettingsPage: View {
    @EnvironmentObject private var bottle: Bottle
    @EnvironmentObject private var steam: Steam
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Location") {
                    Button("Show C: Drive in Finder") { bottle.revealDriveC() }
                        .disabled(!bottle.isCreated)
                }
                LabeledContent("Log") {
                    Button("Open Wine Log") { bottle.openLog() }
                }
                Toggle("Detailed logging", isOn: $bottle.settings.verboseLogging)
                Text("Records more of what Wine and DXMT are doing. Useful when a game won't start; turn it off afterwards because it slows games down.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Stuck game or Steam") {
                    Button("Stop Everything") { Task { await steam.forceStop() } }
                }
                LabeledContent("Start again") {
                    Button("Delete Bottle…", role: .destructive) { confirmingReset = true }
                        .disabled(!bottle.isCreated)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete the Steam bottle?", isPresented: $confirmingReset) {
            Button("Delete Bottle", role: .destructive) {
                Task {
                    try? await bottle.delete()
                    steam.refresh()
                }
            }
        } message: {
            Text("This removes Steam and every game installed through Kiln. Saves that Steam Cloud keeps come back when you reinstall; anything else is lost.")
        }
    }
}

private struct AboutSettings: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var updater: Updater
    @State private var checked = false

    var body: some View {
        Form {
            Section("Kiln") {
                LabeledContent("Build", value: String(updater.currentBuild))
                HStack {
                    if let release = updater.available {
                        Text("Build \(release.build) is available.")
                        Spacer()
                        Button(updater.isInstalling ? "Installing…" : "Update") {
                            Task { try? await updater.install() }
                        }
                        .disabled(updater.isInstalling)
                    } else {
                        Text(checked ? "Kiln is up to date." : "Kiln checks for updates every few hours.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Check Now") {
                            Task {
                                await updater.check()
                                checked = true
                            }
                        }
                    }
                }
            }

            Section("Engine") {
                if let info = engine.info {
                    LabeledContent("Engine build", value: String(info.build))
                    LabeledContent("Wine", value: info.wine)
                    LabeledContent("Direct3D 11 to Metal", value: info.dxmt)
                    LabeledContent("Direct3D to Vulkan", value: info.dxvk)
                } else {
                    Text("Not installed yet.")
                        .foregroundStyle(.secondary)
                }
                Button("Reinstall Engine") { Task { await engine.install() } }
                    .disabled(!engine.isReady)
            }
        }
        .formStyle(.grouped)
    }
}
