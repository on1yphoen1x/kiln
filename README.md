# Kiln

Runs Windows Steam games on Apple Silicon Macs. Kiln installs the Windows version of Steam into its own Windows drive (a Wine bottle), keeps Steam's window working, and lists your installed games with a Play button.

It is built on [Wine](https://www.winehq.org), [DXMT](https://github.com/3Shain/dxmt) for Direct3D 10 and 11 through Metal, and [DXVK-macOS](https://github.com/Gcenx/DXVK-macOS) as a fallback through Vulkan.

## Install

1. Download `Kiln.zip` from the [latest release](https://github.com/on1yphoen1x/kiln/releases/latest).
2. Unzip it, drag Kiln into Applications and open it. macOS blocks it the first time; the release notes say how to allow it.
3. Kiln asks to install Rosetta if your Mac doesn't have it, then downloads the engine (Wine and the graphics layers).
4. Click **Install Steam**, then **Open Steam** and sign in.
5. Install games in Steam. They appear in Kiln's library; click **Play**.

Kiln updates itself, and offers engine updates separately.

## What runs

Most DirectX 10 and 11 games without kernel anti-cheat. Unity games such as Schedule I and Perfect Heist 2 are the main targets.

Games that won't run: anything with kernel-level anti-cheat (Valorant, Fortnite, most competitive shooters with Easy Anti-Cheat or BattlEye in kernel mode). DirectX 12 games need Apple's D3DMetal, which Kiln doesn't include yet.

## If a game won't start

- Settings > Games: switch Graphics to DXVK and try again.
- Settings > Games: turn ESync off if a game hangs while loading.
- For Unity games, add `-force-d3d11-no-singlethreaded` to the game's launch options in Steam.
- Settings > Bottle > Detailed logging, start the game, then open the Wine log.

## Engine

The engine is packaged by the Engine workflow from upstream releases and published as `engine-N` releases. Nothing in it is modified; see `engine/package.sh` and the NOTICE file inside each release for versions, licences and sources.
