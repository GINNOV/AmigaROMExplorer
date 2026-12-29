# Changelog

## 3.2.2 (Build 14) — 2026-12-29

- **Binary-Aware Split-Chip & Variant Scanning:** Automatically pairs split 16-bit `EVEN`/`ODD` (`HI`/`LO`, `U6A`/`U6B`, `ROM0`/`ROM1`) chips in memory to match combined catalog ROMs, and matches 16-bit byte-swapped, doubled 512 KB (`27C400`), and Cloanto-decrypted (with `rom.key`) variants via alternate MD5s.
- **Valid ROMs Not in Catalog Section:** Classifies valid unlisted, experimental, or patched Kickstarts and split chips cleanly with detected version, size, and native checksum status — plus one-click **Inspect** buttons — instead of flagging them as false checksum mismatches or mystery unrecognized files.
- **Segmented Picker Polish:** Added `.labelsHidden()` to Settings, ROM Workshop, Boot Screen Editor, and Emulator Export segmented pickers (removing the stray `"Settings Section"` label).
- **Tests:** Added 3 regression unit tests (**73/73 passing**).

## 3.2.1 (Build 13) — 2026-12-29

- **Modal ROM Workshop Dialog:** Moved **ROM Workshop** out of the 3-column split-view detail pane into its own spacious modal sheet (`980×680` min / `1080×740` ideal) with `Done` (`Esc`), matching `Compare ROMs`, `Export for Emulator`, and `Settings`. Opening and closing the Workshop now preserves your active sidebar and detail navigation state.
- **Hardware Readiness Navigation Fix:** Clicking any ROM in the list while viewing **Hardware Readiness** now immediately switches the detail pane to that ROM.

## 3.2 (Build 12) — 2026-12-29

Adds an interactive Welcome Dashboard, modal tabbed Settings, a built-in headless stdio **MCP Server**, a more compact Ollama default, and real-world ROM folder scanner fixes:

- **Interactive Welcome Dashboard & Upgraded Wizard/About:** Replaced the sparse `"Select a ROM"` empty state with a full launchpad dashboard (`WelcomeDashboardView`) featuring live catalog stats and 8 clickable tool cards (**EPROM Prep**, **Kickstart 1.3 Boot Screen Editor**, **IPS/BPS Patcher**, **Custom 512 KB / 1 MB Builder**, **68k Binary Inspector & Quick Look**, **Hardware Readiness**, **ROM Compare**, and **Emulator/WHDLoad Export**). Updated `OnboardingWizardView` and `AboutView` to match, plus direct Workshop tab routing (`workshopInitialTab`) and updated sidebar badge (`4`).
- **Modal 3-Tab Settings (`⌘,`):** Converted Settings from a floating window into a modal sheet (`680×560`) with **Library**, **Ollama AI**, and **MCP Server** tabs, auto-save footer, and **Done** button.
- **Built-In Headless Stdio MCP Server (`--mcp-server`):** Connect Claude Desktop, Cursor, Codex, or Antigravity directly to Amiga ROM Explorer over JSON-RPC 2.0 stdio with zero Dock icon or window. Exposes **9 tools**: `search_catalog`, `inspect_rom`, `scan_library`, `hardware_readiness`, `compare_roms`, `save_research_profile`, `prep_eprom`, `patch_rom`, and `kickstart13_boot_screen`. Includes copyable JSON/Codex setup snippets and a live **Test MCP Server** handshake verifier in Settings.
- **Space-Efficient Ollama Default:** Switched the default recommended model from `llama3.2` (~2.0 GB) to **`qwen2.5:1.5b` (~986 MB)** (with `gemma3:1b` ~815 MB noted as the smallest alternative) and hardened `OllamaClient` JSON decoding with `decodeIfPresent` defaults for compact 1B–1.5B models.
- **Scanner & Catalog Fixes:**
  - Unified ZIP and loose firmware extensions to include `.adf` and WHDLoad machine suffixes (`.a500`–`.a4000t`, `.cd32`, `.cdtv`).
  - Removed `.skipsPackageDescendants` from `FileManager.enumerator` so folders named `Encrypted-Needs-rom.key` are no longer skipped as macOS Keynote `.key` bundles.
  - Preferred loose uncompressed ROMs over identical zipped backups and deduplicated `matchedMD5s` so duplicate copies no longer trigger false unrecognized/mismatch warnings.
  - Added the 2 missing bootable beta `.adf` MD5s (`Kickstart v2.0 beta 5 r36.067` and `Kickstart v2.05 r37.210`) to `checksums.tsv`.
- **Tests:** Added regression tests across `ZIPArchiveReaderTests`, `LocalROMScanReportTests`, and `AmigaROMMCPServerTests` (**70/70 unit tests passing**).

## 3.1 (Build 11) — 2026-12-29

Adds a visual **Kickstart 1.3 Boot Screen Palette & Vector Editor** directly inside **ROM Workshop**:

- **Live 320×200 Software Renderer:** Pixel-accurate preview of the classic Kickstart 1.3 (`r34.005`) hand-and-disk screen (supporting both 256 KB ROMs and doubled 512 KB `27C400` images, automatically mirroring edits across both halves), with toggles for **Nodes**, **Text Layer**, and **4:3 CRT** aspect ratio.
- **4-Color 12-bit `$0RGB` Palette Editor & Presets:** Native macOS color pickers, live `$0RGB` hex codes, `R`/`G`/`B` nibble steppers (`0`–`F`), coalesced Undo/Redo, and one-click presets (**Original**, **Midnight Dark**, **Amber CRT**, **Phosphor Green**, **Synthwave**, **WB 2.x Grey**).
- **Interactive Vector & Flood-Fill Canvas:** Move vertices and flood-fill seeds by dragging, draw new polyline strokes (`FF <pen>`), place flood-fill seeds (`FE <pen>`), manage operations with live **Vector (`412 B`)** and **Bitmap (`310 B`)** byte budgets, and clear vectors/text or restore original artwork anytime.
- **Pure-Swift SVG Export & Import + IPS Shortcut:** Round-trip vector artwork with Inkscape or `AmigaBootLogo` via native **Export SVG…** / **Import SVG…** (supports `<rect>`, `<line>`, `<polyline>`, `<polygon>`, `<path>`, `<circle>` flood-fill seeds, and `translate(...)`), and share themes legally via **Export .ips Patch…**.
- **Tests & Docs:** Added `KickstartBootScreenEngineTests` (6 new unit tests) and updated **Recipe 9** and the User Guide for the zero-hex visual editor.

## 3.0 (Build 10) — 2026-12-29

Adds a non-destructive native macOS **ROM Workshop & Custom Kickstart Builder** plus full practical documentation:

- **EPROM Hardware Prep:** Repair native Amiga 32-bit end-around-carry checksums, 16-bit byte-swap (EPROM programmers ↔ emulators), double 256 KB → 512 KB (`27C400`/`27C4096`), split 32-bit Kickstarts into paired `HI (U6A)` + `LO (U6B)` chips, join `HI + LO` back into a single ROM, and decrypt Cloanto `AMIROMTYPE1` images with `rom.key`.
- **IPS & BPS Patcher + Bounded Hex/String Editor:** Apply `.ips` (including RLE & truncation) and `.bps` (`BPS1` with full CRC32 verification) patches, export `.ips` deltas from original → modified ROM, edit ASCII strings strictly in-place with a live byte budget, write hex bytes at any offset, undo/redo edits, auto-repair checksums, and inspect a live byte-level diff.
- **AmigaDOS Hunk Relocator & Custom Kickstart Builder:** Parse `HUNK_HEADER`, `HUNK_CODE`, `HUNK_DATA`, `HUNK_BSS`, `HUNK_RELOC32`, and `HUNK_RELOC32SHORT` modules; extract or non-destructively strip base `$4AFC` Resident modules; build custom **256 KB (`$FC0000`)**, **512 KB (`$F80000`)**, or **1 MB Extended (`$E00000 + $F80000`)** ROMs with live capacity gauge and pre-flight validation; and test-launch built ROMs directly in **vAmiga**, **FS-UAE**, or **Amiberry**.
- **Comprehensive Documentation:** Added [docs/GUIDE.md](docs/GUIDE.md), 8 step-by-step [Practical Recipes](docs/RECIPES.md), in-app **Help → User Guide & Practical Recipes** link, and an online guide on `ginnov.github.io`.
- **UI Polish:** Fixed duplicate chevron indicator on the `Status` / `Quality` / `Chipset` filter chips.

## 2.0 (Build 9) — 2026-12-29

Turns Amiga ROM Explorer from a reference browser into a full native macOS Amiga ROM workbench:

- **68k Binary ROM Inspector:** Parse Kickstart headers (`$1111`/`$1114`/`$1116`), Exec version/revision, native Amiga 32-bit additive end-around-carry checksums, `$4AFC` `Resident` module tables (libraries, devices, resources, tasks), MD5/SHA-1/CRC32 with copy buttons, 16-bit byte-swapped EPROM detection, split-ROM chip hints, and Cloanto `AMIROMTYPE1` decryption when `rom.key` is present.
- **Drag-and-Drop Instant Identifier (`⌘I`) & In-Memory `.zip` Scanning:** Drop any `.rom`, `.bin`, `.adf`, or `.zip` archive to inspect and match it immediately; local library scans now inspect `.zip` archives in memory.
- **Quick Look Preview Extension (`AmigaROMExplorerQL`):** Press Spacebar on `.rom` files in Finder to preview Kickstart version, encoding, checksum status, hashes, and `$4AFC` Resident modules.
- **Machine Readiness & Canonical Recommendations:** Readiness dashboard across all 13 Amiga models (Ready / Partial / Missing / Reference) and star badges highlighting canonical recommended ROMs.
- **Emulator & WHDLoad Export Presets:** Export or symlink matched ROMs into exact filenames expected by **vAmiga**, **FS-UAE**, **Amiberry**, **RetroArch (PUAE)**, and **WHDLoad (`Devs:Kickstarts`)**.
- **Side-by-Side ROM Diff / Compare:** Compare metadata, checksums, Resident module version changes (added/removed/changed), and patched byte ranges.
- **Modern & Community ROM Catalog (148 total profiles):** Added Hyperion Kickstart **3.1.4**, **3.2**, **3.2.1**, **3.2.2**, **DiagROM v1.2.1 / v1.3**, **AROS m68k**, and **EmuTOS for Amiga**.
- **List Filtering, Sorting, Multi-Folder Scanning & Audit Export:** Filter by availability, quality/recommended, and chipset; sort by title/version/year/category; scan multiple ROM folders; export scan audit reports to Markdown, CSV, or JSON.
- **Upgraded Ollama Integration:** Auto-discover installed models from `/api/tags`, per-ROM re-research & profile reset, cancel button for bulk research, and binary telemetry grounded into LLM prompts.
- **Wikimedia Hardware Photography:** Real museum/archive photographs on hardware cards and readiness views (see `THIRD_PARTY_NOTICES.md`).
- **Hardening & Reliability:** Fixed concurrency/progress race, off-main single-pass streaming MD5 scanner, deduplicated catalog IDs, parser/knowledge base accuracy (A1000 256 KB WCS RAM, Kickstart 1.2/1.3 256 KB ROM), Sparkle EdDSA signed ZIP appcast updates, and hermetic unit tests (45/45 passing).

## 1.0 (Build 8) — 2026-12-28

- Initial standalone release with bundled reference catalog (125 profiles), local ROM matching, setup wizard, optional Ollama enrichment, and Sparkle auto-update support.
