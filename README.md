# Amiga ROM Explorer

Native macOS Amiga Kickstart ROM workbench, firmware atlas, and custom ROM builder — interactive welcome launchpad, 68k binary inspection, Finder Quick Look, EPROM prep (`HI`/`LO`, double, byte-swap), IPS/BPS patching, visual Kickstart 1.3 boot screen palette & vector editor (with SVG round-trip), AmigaDOS hunk relocation for custom 512 KB / 1 MB Kickstarts, emulator/WHDLoad export, built-in headless MCP server (`--mcp-server`) for AI agents, and optional local Ollama enrichment.

[![Download Latest Release](https://img.shields.io/github/v/release/GINNOV/AmigaROMExplorer?label=Download%20Latest%20Release&style=for-the-badge&color=2ea043)](https://github.com/GINNOV/AmigaROMExplorer/releases/latest) [![User Guide](https://img.shields.io/badge/Docs-Guide%20%26%20Recipes-ff6b35?style=for-the-badge)](docs/GUIDE.md) [![Changelog](https://img.shields.io/badge/Changelog-What's%20New-0969da?style=for-the-badge)](CHANGELOG.md) [![ginnov.github.io](https://img.shields.io/badge/Website-ginnov.github.io-6e40c9?style=for-the-badge)](https://ginnov.github.io)

![Amiga ROM Explorer main window](docs/screenshot.png)

## Install

Requires **macOS 15 or later**. Download the latest universal (Apple silicon & Intel) DMG from [Releases](https://github.com/GINNOV/AmigaROMExplorer/releases/latest), drag **AmigaROMExplorer.app** into **Applications**, and open it once to register the Quick Look preview extension for `.rom` files.

Because the app is not notarized with Apple, macOS may block the first launch — remove quarantine with `xattr -rc "/Applications/AmigaROMExplorer.app"` or drag it onto [Sentinel](https://github.com/alienator88/Sentinel) (**Unquarantine** only, not self-sign). Once installed, updates are built in via **Amiga ROM Explorer → Check for Updates…**.

## Documentation & Recipes

- **[User Guide](docs/GUIDE.md)** — Complete walkthrough of inspection, Quick Look, ROM Workshop, custom Kickstart building, emulator export, and Ollama enrichment.
- **[Practical Recipes](docs/RECIPES.md)** — 9 step-by-step guides (including why to build a custom ROM, burning Kickstart 1.3 to 27C400, splitting A1200 `U6A`/`U6B` chips, decrypting Cloanto ROMs with `rom.key`, applying/creating `.ips`/`.bps` patches, building a 1 MB extended Kickstart, WHDLoad setup, safe string editing, and recoloring/altering the Kickstart 1.3 hand-and-disk boot screen).
- **[Online Guide](https://ginnov.github.io/littlethings/amiga/amigaromexplorer_guide.html)** — Web version on `ginnov.github.io`.

## Want to build or tweak the code yourself?

Give this to your coding agent to get Amiga ROM Explorer built and running locally if you want to massage the code yourself:

```text
Clone https://github.com/GINNOV/AmigaROMExplorer and build and test AmigaROMExplorer.xcodeproj on macOS 15+ (the Sparkle SwiftPM dependency resolves automatically and the reference catalog is bundled in AmigaROMExplorer/Resources/). Launch the app and let me know when it's ready to edit.
```

## More in the Amiga Suite

Part of the open-source Amiga tools collection at [ginnov.github.io](https://ginnov.github.io):

| Project | What it does |
| --- | --- |
| [ADFinder](https://github.com/GINNOV/ADFinder) | Finder-style macOS manager for ADF/HDF disks — X-Copy Pro, NDOS trackloaders, DD/HD & RDB partitions, Bootblock Manager & Edit in PixDeluxe |
| [AuDeluxe](https://github.com/GINNOV/AuDeluxe) | macOS tracker player with ProTracker 2.3D view & Paula scope, IFF 8SVX, ADF audio extractor, WAV export & playable Quick Look |
| [PixDeluxe](https://github.com/GINNOV/PixDeluxe) | macOS Amiga pixel-art editor, IFF/ILBM/PBM viewer, folder browser, batch PNG/JPEG converter & built-in Finder Quick Look |
| [IFFViewer](https://github.com/GINNOV/IFFViewer) | Standalone macOS Finder thumbnails & Spacebar Quick Look previews for Amiga IFF images |
| [AmigaPlayground](https://github.com/GINNOV/AmigaPlayground) | Native macOS 68k assembly IDE with local Apple Silicon MLX AI, `vasm`, ADF export & emulator integration |
| [AmigaLoginScreen](https://github.com/GINNOV/AmigaLoginScreen) | Universal macOS droplet & CLI for classic Kickstart boot screens or pixel art on desktop & macOS 14+ lock screen |
| [send2adf](https://github.com/GINNOV/send2adf) | Lightweight C CLI to package files & folders into bootable 880 KB Amiga ADF disk images |
| [swiftlibIFF](https://github.com/GINNOV/swiftlibIFF) | Memory-safe zero-dependency Swift Package (`CSafeIFF` + `SwiftLibIFF`) for decoding Amiga IFF/ILBM/PBM images |
| [aMiLa](https://github.com/GINNOV/aMiLa) | Amiga 68k AI fine-tuning pipeline, MLX runtime, verified ASM/C dataset corpus & vAmigaWeb MCP server |
| [amiga-tutorials](https://github.com/GINNOV/amiga-tutorials) | Commodore Amiga 68k assembly tutorials, *Total Amiga Assembler* archive & NDK 3.9 starter project |

## Links & License

- [More screenshots & info](https://ginnov.github.io/littlethings/amiga/amigaromexplorer_learnmore.html) · [User Guide](https://ginnov.github.io/littlethings/amiga/amigaromexplorer_guide.html) · [CHANGELOG.md](CHANGELOG.md) · [Releases](https://github.com/GINNOV/AmigaROMExplorer/releases/latest) · [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) · [LICENSE](LICENSE) (Amiga ROM Explorer never distributes copyrighted ROM images)
