# Amiga ROM Explorer — Practical Recipes

Step-by-step walkthroughs for real-world Amiga ROM tasks using **Amiga ROM Explorer 3.0**.

---

## Recipe 1: Identify an Unknown `.rom` or `.zip` File

**Goal:** Find out which Kickstart version an unknown file is, whether its dump is healthy, and what modules are inside — without adding it to your library.

1. Drag the `.rom`, `.bin`, `.adf`, or `.zip` file anywhere onto the **Amiga ROM Explorer** window (or press `⌘I` / **File → Identify ROM File…**).
2. In the **ROM Inspector** sheet, read the **Header & Checksums** card:
   - Check **Kickstart Version** and **ROM Layout** (e.g., `v34.5 · 256 KB Kickstart`).
   - Verify **Native Checksum** shows a green **Valid** badge.
   - If the file is encrypted by Cloanto, place your `rom.key` in the same folder and re-open it.
3. If the MD5 matches a known entry, click **Show in Catalog** to jump directly to its hardware compatibility and history notes.
4. Use the filter box under **Resident Modules** (e.g., type `scsi` or `dos`) to inspect exact embedded library/device versions.

> **Quick tip:** Select any `.rom` file in Finder and press **Spacebar** to see the same telemetry via Quick Look.

---

## Recipe 2: Prep a Kickstart 1.3 ROM for a 27C400 EPROM (Amiga 500)

**Goal:** Convert a standard 256 KB big-endian Kickstart 1.3 ROM into a 512 KB byte-swapped image ready for an XGecu/TL866 EPROM programmer.

1. Select your on-disk Kickstart 1.3 ROM in the catalog and click **Open in Workshop** (or press `⌘E` and load it manually).
2. Confirm the top status pill says **Checksum valid** (`256 KB`).
3. On the **EPROM Prep** tab:
   - Click **Run** on **Double 256 KB → 512 KB**. The buffer becomes `512 KB` (`27C400`/`27C4096` ready) and the checksum remains valid.
   - Click **Run** on **16-bit Byte-Swap** so each 16-bit word matches little-endian EPROM programmer expectations.
4. Click **Export ROM…** and save as `kick13-27c400-swapped.bin`.
5. Burn to your erased 27C400/27C4096 EPROM and verify against the exported file.

---

## Recipe 3: Split a 512 KB Amiga 1200 Kickstart into `U6A` (HI) & `U6B` (LO) Chips

**Goal:** Prepare paired 16-bit EPROM images for a 32-bit Amiga (`A1200`, `A3000`, `A4000`).

1. Open your verified-good 512 KB Kickstart 3.1 (`r40.068`) in **ROM Workshop**.
2. On the **EPROM Prep** tab, click **Run** on **Split → HI (U6A) + LO (U6B)**.
3. Choose an output folder. The app writes:
   - `<name>-HI-U6A.bin` (256 KB, even 16-bit words)
   - `<name>-LO-U6B.bin` (256 KB, odd 16-bit words)
4. *(Optional programmer step)* Load each `.bin` back into the workshop, run **16-bit Byte-Swap**, and re-export if your programmer expects byte-swapped input.
5. **Sanity check:** Click **Join HI + LO → Single ROM**, pick both unswapped chips, and confirm the top badge returns to **Checksum valid** with the exact original MD5!

---

## Recipe 4: Decrypt an Amiga Forever Cloanto ROM with Your `rom.key`

**Goal:** Convert a legally purchased Cloanto `AMIROMTYPE1` encrypted ROM into a plain unencrypted `.rom` for MiSTer FPGA, vAmiga, or real hardware.

1. Open the encrypted `.rom` file in **ROM Workshop** (`⌘E`). The **Encoding** row displays `Cloanto Encrypted (Needs rom.key)`.
2. On the **EPROM Prep** tab, click **Run** on **Decrypt Cloanto ROM**.
3. Select your `rom.key` file when prompted.
4. Confirm the status updates to **Checksum valid** and the Kickstart header version appears.
5. Click **Export ROM…** to save the unencrypted `.rom`.

---

## Recipe 5: Apply a Community `.ips`/`.bps` Patch (or Create Your Own `.ips` Patch)

**Goal:** Safely patch a Kickstart ROM and verify every modified byte before saving.

### Applying a patch
1. Load your clean base ROM in **ROM Workshop** and switch to **Patch & Hex**.
2. Leave **Auto-repair checksum** turned on.
3. Click **Apply .ips / .bps Patch…** and choose the patch file.
   - For `.bps` patches, CRC32 checksums of both the source ROM and patched output are verified automatically.
4. Review the **Live Diff vs Original** card to inspect differing byte counts and exact `$OFFSET` ranges.
5. Click **Test in Emulator** or **Export ROM…**.

### Creating a shareable `.ips` patch
1. Start from the clean original ROM in **ROM Workshop**.
2. Make your edits (string edit, hex patch, or module change).
3. Click **Export .ips Patch…** to save only the binary delta — share the `.ips` file without ever redistributing copyrighted ROM bytes.

---

## Recipe 6: Build a Custom 1 MB Kickstart ROM (`$E00000 + $F80000`)

**Goal:** Inject modern AmigaDOS hunk modules (e.g., `compactflash.device`, `PFS3AIO`, updated `icon.library`) into a custom 1 MB extended Kickstart build.

1. Open your 512 KB base Kickstart ROM (e.g., `3.1 r40.068` for A1200) in **ROM Workshop** and switch to the **Module Builder** tab.
2. Under **Custom Kickstart Layout**, select **1 MB Extended ($E00000 + $F80000)**.
   - Standard 512 KB stays intact in the upper `$F80000` half; your new modules are relocated to `$E00000` in the lower half.
3. *(Optional)* In **Base ROM Resident Modules**, click **Extract** to save any existing module, or **Strip** to disable an unwanted resident (such as `workbench.library` if loading it from disk).
4. Click **Add Module…** and select one or more AmigaDOS hunk binaries (`.library`, `.device`, filesystem). Check the **Capacity Gauge** and **Pre-Flight Checks** panel.
5. Click **Build Custom ROM**. The app relocates all `HUNK_RELOC32` / `HUNK_RELOC32SHORT` pointers to exact ROM addresses and computes valid native Amiga checksums for both halves.
6. Click **Test in Emulator** to verify boot in `vAmiga` / `FS-UAE`, then click **Export 1 MB Extended + Standard Pair…** (or split each 512 KB half to HI/LO EPROM chips).

---

## Recipe 7: Set Up WHDLoad, vAmiga, FS-UAE & RetroArch in One Shot

**Goal:** Organize ROMs from multiple folders into exact filenames expected by your emulators and WHDLoad.

1. Open **Settings** (`⌘,`) → **Local library** and click **Add Folder…** for each ROM folder you own (e.g., Amiga Forever, Downloads, archive `.zip` folder).
2. Review the scan summary and optionally click **Export Report** (`.md`, `.csv`, or `.json`) to keep an audit log of mismatches or unrecognized files.
3. Open **Hardware Readiness** in the sidebar to verify each Amiga system shows **Ready** (e.g., A1200 has `KS 3.1 r40.068`, CD32 has both Kickstart and Extended ROM).
4. Choose **File → Export for Emulator…**.
5. Pick a preset (`WHDLoad (Devs:Kickstarts)`, `vAmiga`, `FS-UAE`, `Amiberry`, or `RetroArch (PUAE)`), choose **Copy files** or **Create symlinks** (zipped ROMs extract automatically), and click **Export…**.

---

## Recipe 8: Customize a ROM Banner String Safely (No Pointer Corruption)

**Goal:** Change an ASCII version banner or label inside a ROM without shifting offsets or breaking the checksum.

1. Open your ROM in **ROM Workshop** and switch to **Patch & Hex**.
2. In **Bounded String Editor**, type a search term (e.g., `Kickstart` or `exec`) and click **Scan**.
3. Click the matching string row. Notice the live byte counter (e.g., `18 / 24 bytes`).
4. Enter your replacement text — the **Apply** button stays disabled if you exceed the original slot's byte budget, protecting every downstream pointer in the ROM.
5. With **Auto-repair checksum** enabled, click **Apply**.
6. Use **Undo** / **Redo** anytime, verify **Live Diff vs Original**, test in an emulator, and export via **Export ROM…**.
