import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var steam: Steam

    var body: some View {
        Group {
            if !engine.isReady {
                EngineSetupView()
            } else if !steam.isInstalled {
                SteamSetupView()
            } else {
                LibraryView()
            }
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}

private struct SetupPanel<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.orange)
            Text(title)
                .font(.title.weight(.semibold))
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            actions
                .padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct EngineSetupView: View {
    @EnvironmentObject private var engine: Engine

    var body: some View {
        switch engine.state {
        case .checking:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .needsRosetta:
            SetupPanel(
                symbol: "cpu",
                title: "Install Rosetta",
                message: "Windows games are built for Intel processors. Rosetta is Apple's free translator that lets your Mac run them. It takes about a minute and asks for your password."
            ) {
                Button("Install Rosetta") { Task { await engine.installRosetta() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }

        case .missing:
            SetupPanel(
                symbol: "shippingbox",
                title: "Download the game engine",
                message: "Kiln runs Windows games with Wine and DXMT. They download once (a few hundred MB) and update separately from the app."
            ) {
                Button("Download") { Task { await engine.install() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }

        case .downloading(let fraction):
            SetupPanel(symbol: "arrow.down.circle", title: "Downloading the engine", message: "You can leave this window open and do something else.") {
                ProgressView(value: fraction) {
                    Text("\(Int(fraction * 100))%")
                        .monospacedDigit()
                }
                .frame(width: 320)
            }

        case .unpacking:
            SetupPanel(symbol: "shippingbox", title: "Unpacking", message: "Almost done.") {
                ProgressView().controlSize(.small)
            }

        case .failed(let reason):
            SetupPanel(symbol: "exclamationmark.triangle", title: "Setup stopped", message: reason) {
                Button("Try Again") { Task { await engine.refresh() } }
                    .controlSize(.large)
            }

        case .ready:
            EmptyView()
        }
    }
}

private struct SteamSetupView: View {
    @EnvironmentObject private var steam: Steam
    @EnvironmentObject private var bottle: Bottle

    var body: some View {
        SetupPanel(
            symbol: "gamecontroller",
            title: "Install Steam",
            message: "Kiln makes a Windows drive for Steam and installs the Windows version of Steam into it. Sign in with your normal account. Windows games you own will download inside Kiln."
        ) {
            VStack(spacing: 12) {
                if let status = statusText {
                    ProgressView().controlSize(.small)
                    Text(status).foregroundStyle(.secondary)
                } else {
                    Button("Install Steam") { Task { await steam.setUp() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                if let error = steam.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                    Button("Open Log") { bottle.openLog() }
                        .buttonStyle(.link)
                }
            }
        }
    }

    private var statusText: String? {
        switch steam.activity {
        case .creatingBottle: "Making the Windows drive…"
        case .downloadingInstaller: "Downloading Steam…"
        case .installing: "Installing Steam…"
        default: nil
        }
    }
}
