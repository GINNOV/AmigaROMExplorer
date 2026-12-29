# Changelog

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
