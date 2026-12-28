import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var steam: Steam
    @EnvironmentObject private var bottle: Bottle
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var updater: Updater

    private let columns = [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 20)]

    var body: some View {
        VStack(spacing: 0) {
            notices
            if steam.games.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(steam.games) { game in
                            GameCard(game: game, isRunning: steam.runningGameIDs.contains(game.id)) {
                                steam.play(game)
                            }
                        }
                    }
                    .padding(24)
                }
            }
        }
        .navigationTitle("Library")
        .navigationSubtitle(steamStatus)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if steam.isRunning {
                    Button("Show Steam") { steam.open() }
                    Button("Quit Steam") { Task { await steam.quit() } }
                        .disabled(steam.activity == .stopping)
                } else {
                    Button("Open Steam") { steam.open() }
                        .disabled(steam.activity == .starting)
                }
                Menu {
                    Button("Run Windows Program…") { chooseProgram(bottle: bottle) }
                    Button("Show C: Drive in Finder") { bottle.revealDriveC() }
                    Button("Open Wine Log") { bottle.openLog() }
                    Divider()
                    Button("Stop Everything") { Task { await steam.forceStop() } }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    private var steamStatus: String {
        switch steam.activity {
        case .starting: return "Starting Steam…"
        case .stopping: return "Stopping…"
        default: return steam.isRunning ? "Steam is open" : "Steam is closed"
        }
    }

    @ViewBuilder
    private var notices: some View {
        if let error = steam.errorMessage {
            Notice(text: error, tint: .red) {
                Button("Open Log") { bottle.openLog() }
            }
        }
        if let release = updater.available {
            Notice(text: "Kiln build \(release.build) is ready.", tint: .orange) {
                Button(updater.isInstalling ? "Installing…" : "Update") {
                    Task {
                        do {
                            try await updater.install()
                        } catch {
                            steam.errorMessage = error.localizedDescription
                        }
                    }
                }
                .disabled(updater.isInstalling)
            }
        }
        if let build = engine.updateBuild {
            Notice(text: "Engine \(build) is available. Steam and games close while it installs.", tint: .orange) {
                Button("Update Engine") {
                    Task {
                        await steam.forceStop()
                        await engine.install()
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("No games installed yet")
                .font(.title2.weight(.semibold))
            Text("Open Steam, sign in and install a game. It shows up here once it has downloaded, and you can start it with Play.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Open Steam") { steam.open() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(steam.isRunning || steam.activity == .starting)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Notice<Action: View>: View {
    let text: String
    let tint: Color
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(text)
                .lineLimit(3)
            Spacer()
            action
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(tint.opacity(0.08))
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct GameCard: View {
    let game: Game
    let isRunning: Bool
    let play: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AsyncImage(url: game.headerURL) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Text(game.name)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding()
                    }
                }
            }
            .aspectRatio(460.0 / 215.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(isRunning ? "Running" : "Play", action: play)
                    .buttonStyle(.borderedProminent)
                    .tint(isRunning ? .gray : .orange)
                    .disabled(isRunning || !game.isInstalled)
            }
        }
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([game.folder])
            }
            Button("Open Store Page") {
                if let url = URL(string: "https://store.steampowered.com/app/\(game.id)") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private var status: String {
        if isRunning { return "Playing now" }
        return game.isInstalled ? "Installed" : "Downloading or updating in Steam"
    }
}
