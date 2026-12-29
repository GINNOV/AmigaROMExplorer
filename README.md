# Amiga ROM Explorer

Native macOS atlas for Commodore Amiga Kickstart, extended ROM, boot ROM, bootstrap, and cartridge firmware — with optional local ROM matching and Ollama deep research.

[![Download Latest Release](https://img.shields.io/github/v/release/GINNOV/AmigaROMExplorer?label=Download%20Latest%20Release&style=for-the-badge&color=2ea043)](https://github.com/GINNOV/AmigaROMExplorer/releases/latest)

## Features

- Shipped reference catalog of Amiga firmware entries and offline research profiles (no ROM files required).
- Hardware mapping across A1000, A500/A500+, A600/A600HD, A1200, A2000, A3000, A4000/A4000T, CDTV, CD32, and A570.
- Optional local ROM folder scanning with streaming MD5 checksum matching and mismatch/archive reporting.
- Optional local LLM enrichment via [Ollama](https://ollama.com).

## Install

Requires **macOS 15 or later**. Download the latest DMG from [Releases](https://github.com/GINNOV/AmigaROMExplorer/releases/latest) and drag **Amiga ROM Explorer** into **Applications**.

## Building & Testing

Open `AmigaROMExplorer.xcodeproj` in Xcode, or run unit tests from the terminal:

```bash
xcodebuild test \
  -project AmigaROMExplorer.xcodeproj \
  -scheme AmigaROMExplorer \
  -destination 'platform=macOS' \
  -only-testing:AmigaROMExplorerTests
```

To regenerate the bundled research profiles from a manifest (without altering `checksums.tsv` unless local ROM files sit beside the manifest):

```bash
MANIFEST_PATH=AmigaROMExplorer/Resources/manifest.tsv ./Scripts/generate_bundled_catalog.sh
```

To package a universal Release DMG and sign the Sparkle appcast update:

```bash
./distribution/build_and_package.sh --no-bump
```

Pass `--regenerate-catalog` to refresh bundled research profiles before archiving, and set `SPARKLE_PRIVATE_KEY` or `SPARKLE_PRIVATE_KEY_PATH` (or have the signing key in Keychain).

## License

See [LICENSE](LICENSE). Amiga ROM Explorer never distributes copyrighted ROM images.
