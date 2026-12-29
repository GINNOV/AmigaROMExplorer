# Amiga ROM Explorer — User Guide

Amiga ROM Explorer is a native macOS Kickstart ROM workbench, firmware atlas, and Quick Look previewer for Commodore Amiga preservationists, retro-hardware owners, and emulator users.

> **Legal note:** Amiga ROM Explorer never bundles, downloads, or redistributes copyrighted Commodore or Hyperion ROM images. All inspection, patching, and custom building operate strictly on files you legally own locally.

---

## 1. Quick Start

On first launch, the Setup Wizard lets you choose between two modes:

- **Reference Catalog Mode (default):** Browse all **148 researched firmware profiles** immediately — including Kickstart `0.7`–`3.1`, modern Hyperion `3.1.4` / `3.2` / `3.2.1` / `3.2.2`, `DiagROM v1.2.1` / `v1.3`, `AROS m68k`, `EmuTOS`, CDTV/CD32/A570 Extended ROMs, A3000 Boot ROMs, A1000 Bootstrap, and classic freezer cartridges.
- **Local Library Mode:** Point **Settings → Local library** at **one or more folders** on your Mac (e.g., Amiga Forever, FS-UAE, Downloads). Amiga ROM Explorer scans recursively in a single pass, hashes `.rom`, `.bin`, `.adf`, and **in-memory `.zip` archives** using streaming MD5, and links every recognized file to its catalog entry.

---

## 2. Catalog, Filters & Hardware Readiness

- **Sidebar Collections:** Browse by firmware type (`Kickstart`, `Extended ROM`, `Boot ROM`, `Bootstrap`, `Cartridges`) or by Amiga hardware model (`A1000` through `A4000T`, `CDTV`, `CD32`, `A570`).
- **Filter Chips & Sorting:** Narrow the ROM list by:
  - **Status:** `All`, `On Disk`, `Missing`
  - **Quality:** `All`, `Verified Good`, `Recommended` (star badge = canonical ROM for that machine)
  - **Chipset:** `All`, `OCS`, `ECS`, `AGA`
  - Sort by **Title**, **Version**, **Year**, or **Category**.
- **Hardware Readiness Dashboard:** Select **Hardware Readiness** in the sidebar to see a visual grid of all 13 Amiga systems with real museum photography and a live checklist (`Ready`, `Partial`, `Missing ROMs`).

---

## 3. Binary Inspection & Finder Quick Look

Selecting any on-disk ROM — or dropping any `.rom`, `.bin`, `.adf`, or `.zip` file onto the window (**File → Identify ROM File…**, `⌘I`) — runs the 68k binary inspector:

- **Kickstart Header:** Reads `$1111` (256 KB), `$1114` (512 KB), and `$1116` (Extended/CD32) magic headers, ROM version/revision, Exec version/revision, and initial PC.
- **Native Amiga Checksum:** Verifies the 32-bit big-endian additive end-around-carry checksum at `end − $18`. Invalid dumps are flagged immediately.
- **`$4AFC` Resident Modules:** Scans and lists embedded libraries, devices, resources, and tasks with their ROM address, version, and type.
- **Automatic Format Detection:** Detects **16-bit byte-swapped** EPROM dumps, **Cloanto `AMIROMTYPE1`** encrypted images (decrypting automatically when `rom.key` sits nearby), and **split HI/LO chip pairs** (`U6A`/`U6B`, `ROM0`/`ROM1`).
- **Hashes with One-Click Copy:** Copy MD5, SHA-1, and CRC32 directly from the detail or inspector sheet.
- **Finder Quick Look:** After launching the app once, select any `.rom` file in Finder and press **Spacebar** for an instant preview of its header, checksum status, hashes, and embedded modules.

---

## 4. ROM Workshop (`⌘E`)

Every edit in the **ROM Workshop** happens non-destructively in memory with full **Undo / Redo**, **Reset**, live **Amiga checksum status**, and **Export ROM…** (always writes to a new file).

### Tab 1 — EPROM Prep
- **Repair Amiga Checksum:** Recomputes and writes a valid checksum at `end − $18`.
- **16-bit Byte-Swap:** Converts between emulator big-endian order and EPROM programmer byte order (e.g., XGecu / TL866).
- **Double 256 KB → 512 KB:** Mirrors a Kickstart 1.2/1.3 image twice so it burns cleanly onto 27C400 / 27C4096 chips.
- **Split → HI (`U6A`) + LO (`U6B`):** Splits a 32-bit 512 KB ROM into paired 16-bit chip dumps for A1200/A3000/A4000 hardware.
- **Join HI + LO → Single ROM:** Interleaves two 16-bit chip dumps back into one emulator-ready `.rom`.
- **Decrypt Cloanto ROM:** Decrypts an `AMIROMTYPE1` ROM using your local `rom.key`.

### Tab 2 — Patch & Hex
- **Apply `.ips` / `.bps` Patch:** Applies standard IPS (including RLE & truncation) and BPS v1 patches (with CRC32 verification of source, target, and patch). Optional **Auto-repair checksum** keeps the Amiga checksum valid.
- **Export `.ips` Patch:** Generates a shareable `.ips` diff between the original ROM and your modified working buffer.
- **Bounded String Editor:** Searches printable ASCII strings inside the ROM and lets you edit them **strictly in-place** with a live byte-length counter so pointers are never shifted.
- **Hex Patcher:** Write hex bytes at any offset (`0x...` or `$...`) with a live **Diff vs Original** panel showing exact changed byte ranges.

### Tab 3 — Boot Screen (Kickstart 1.3 Visual Editor)
- Works on standard **Kickstart 1.3 (`r34.005`) 256 KB** ROMs and **doubled 512 KB** (`27C400`) copies — automatically mirroring edits across both halves and repairing native Amiga checksums.
- **Live 320×200 Preview:** Renders the hand-and-disk `strap` vector/flood-fill stream and 1-bit text bitmaps accurately with toggles for **Nodes**, **Text Layer**, and **4:3 CRT** aspect ratio.
- **4-Color 12-bit `$0RGB` Palette:** Edit colors visually with native color pickers or `R`/`G`/`B` nibble steppers (`0`–`F`), or apply one-click presets (**Original**, **Midnight Dark**, **Amber CRT**, **Phosphor Green**, **Synthwave**, **WB 2.x Grey**).
- **Interactive Vector & Flood-Fill Canvas:** Drag vertices/seeds in **Move** mode, add polyline strokes in **Draw Line** mode, or drop flood-fill seeds in **Flood Fill** mode while watching the live **412-byte Vector** and **310-byte Bitmap** budget gauges.
- **SVG Round-Trip & IPS Sharing:** **Export SVG…** / **Import SVG…** directly (compatible with Inkscape and `AmigaBootLogo`), or click **Export .ips Patch…** to share your theme legally without redistributing ROM bytes.

### Tab 4 — Module Builder (Native macOS Remus-style)
- Choose a target layout: **256 KB (`$FC0000`)**, **512 KB (`$F80000`)**, or **1 MB Extended (`$E00000` + `$F80000`)**.
- **Extract** any `$4AFC` Resident module from your base ROM, or **Strip / Restore** modules non-destructively.
- **Add AmigaDOS Hunk Modules** (`.library`, `.device`, filesystems) — the built-in relocator parses `HUNK_HEADER`, `HUNK_CODE`, `HUNK_DATA`, `HUNK_BSS`, `HUNK_RELOC32`, and `HUNK_RELOC32SHORT` and relocates 32-bit addresses directly to the target ROM base address.
- Check the live **Capacity Gauge** and **Pre-Flight Checks** (warns about missing `exec.library`, duplicates, or space overflow).
- Click **Build Custom ROM**, then **Test in Emulator** (auto-detects `vAmiga`, `FS-UAE`, `Amiberry`, or reveals the staged ROM in Finder), **Export ROM…**, or **Export 1 MB Extended + Standard Pair…**.

---

## 5. Emulator & WHDLoad Export + Audit Reports

- Open **File → Export for Emulator…** to copy or symlink your matched on-disk ROMs into exact layouts expected by **vAmiga**, **FS-UAE**, **Amiberry**, **RetroArch (PUAE)**, and **WHDLoad (`Devs:Kickstarts`)**. ROMs stored inside `.zip` archives are automatically extracted and copied.
- In **Settings**, click **Export Report** beside your scan summary to save a Markdown (`.md`), CSV (`.csv`), or JSON (`.json`) audit of mismatches, unrecognized files, and skipped archives.

---

## 6. Optional Local Ollama Enrichment

Amiga ROM Explorer works 100% offline using its shipped 148-profile research cache. To generate deeper AI notes for uncached or custom ROMs:

1. Install [Ollama](https://ollama.com/download) and pull a compact model (e.g., `ollama pull qwen2.5:1.5b` — ~986 MB; or `gemma3:1b` at ~815 MB for minimal disk footprint).
2. Enable **LLM sub-agents** in **Settings** and click **Test Ollama Connection** — installed models populate automatically in the model picker.
3. For on-disk ROMs, prompts are grounded in verified binary telemetry (header, checksum status, and actual `$4AFC` Resident modules).
4. Use **Re-research with Ollama** per ROM or **Refresh Missing Research** / **Cancel** in the sidebar.

---

## 7. Built-In MCP Server (Claude, Cursor, Codex & Antigravity)

When you prefer an external AI agent instead of running Ollama locally, **Amiga ROM Explorer** ships with a headless stdio MCP server (`--mcp-server`) — zero Dock icon, zero background daemon.

Open **Settings (`⌘,`) → MCP Server** to copy your exact config snippet and run **Test MCP Server**:

```json
{
  "mcpServers": {
    "amiga-rom-explorer": {
      "command": "/Applications/AmigaROMExplorer.app/Contents/MacOS/AmigaROMExplorer",
      "args": ["--mcp-server"]
    }
  }
}
```

Or add it directly in Codex CLI:

```bash
codex mcp add amiga-rom-explorer -- "/Applications/AmigaROMExplorer.app/Contents/MacOS/AmigaROMExplorer" --mcp-server
```

### Exposed MCP Tools (9)

- `search_catalog` — Search bundled ROM profiles by keyword, category, or machine.
- `inspect_rom` — Inspect headers, native checksums, encoding, hashes, catalog match, and `$4AFC` Resident modules (supports `.zip`).
- `scan_library` — Scan local ROM folders and report matches, skipped archives, mismatches, and unrecognized files.
- `hardware_readiness` — Check canonical Kickstart & Extended ROM readiness across all 13 Amiga models.
- `compare_roms` — Diff two ROMs (metadata, Resident version changes, and changed byte ranges).
- `save_research_profile` — Save AI-generated research straight into Amiga ROM Explorer's local cache.
- `prep_eprom` — Run `repair_checksum`, `byte_swap`, `double_256_to_512`, `split_hi_lo`, or `decrypt_cloanto`.
- `patch_rom` — Apply `.ips`/`.bps` patches or create shareable `.ips` binary deltas.
- `kickstart13_boot_screen` — Inspect, recolor (by preset or 4 `$0RGB` colors), or export SVG for Kickstart 1.3 (`r34.005`).

---

Ready for concrete walkthroughs? See **[Practical Recipes](RECIPES.md)**.
