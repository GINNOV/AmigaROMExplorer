import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkshopTab: String, CaseIterable, Identifiable {
    case eprom = "EPROM Prep"
    case patchHex = "Patch & Hex"
    case bootScreen = "Boot Screen"
    case builder = "Module Builder"

    var id: String { rawValue }
}

struct ROMWorkshopView: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: WorkshopTab = .eprom
    @State private var sourceName: String = ""
    @State private var originalData: Data?
    @State private var workingData: Data?
    @State private var undoStack: [Data] = []
    @State private var redoStack: [Data] = []
    @State private var lastEditWasCoalesced = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false

    // Patch & Hex state
    @State private var stringQuery = ""
    @State private var foundStrings: [ROMStringOccurrence] = []
    @State private var selectedString: ROMStringOccurrence?
    @State private var replacementString = ""
    @State private var autoRepairChecksum = true
    @State private var hexOffsetInput = "0x000010"
    @State private var hexBytesInput = ""

    // Builder state
    @State private var builderLayout: ROMLayoutPreset = .kickstart512KB
    @State private var removedResidentOffsets: Set<Int> = []
    @State private var addedModules: [BuilderModuleInput] = []
    @State private var lastBuildOutput: ROMBuildOutput?
    @State private var romVersionInput = "40"
    @State private var romRevisionInput = "68"

    private var inspection: ROMBinaryInspection? {
        guard let workingData else { return nil }
        return ROMBinaryInspector.inspect(data: workingData, fileName: sourceName)
    }

    private var byteDiff: ByteDiffSummary? {
        guard let originalData, let workingData, originalData != workingData else { return nil }
        return ROMDiffEngine.buildByteDiff(left: originalData, right: workingData)
    }

    var body: some View {
        ZStack {
            AmigaBackground()

            VStack(spacing: 0) {
                topHeader
                Divider()

                if workingData == nil && selectedTab != .builder && selectedTab != .bootScreen {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if let statusMessage {
                                statusBanner(statusMessage, isError: isErrorStatus)
                            }

                            switch selectedTab {
                            case .eprom: epromTab
                            case .patchHex: patchHexTab
                            case .bootScreen:
                                BootScreenEditorView(
                                    workingData: workingData,
                                    originalData: originalData,
                                    sourceName: sourceName,
                                    autoRepairChecksum: autoRepairChecksum,
                                    onLoadROM: { loadROMFromPanel() },
                                    onCommitROM: { nextData, message, coalesceUndo in
                                        commitBootScreenROM(nextData, message: message, coalesceUndo: coalesceUndo)
                                    },
                                    onExportIPS: { exportIPSPatch() },
                                    onError: { msg in showStatus(msg, isError: true) }
                                )
                            case .builder: builderTab
                            }
                        }
                        .padding(20)
                    }
                }
            }
        }
        .frame(minWidth: 980, idealWidth: 1080, minHeight: 680, idealHeight: 740)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .onAppear {
            loadInitialIfNeeded()
        }
        .onChange(of: viewModel.workshopInitialData) { _, newData in
            if let newData {
                load(data: newData, name: viewModel.workshopInitialName ?? "rom.bin")
            }
        }
        .onChange(of: viewModel.workshopInitialTab) { _, newTab in
            if let newTab {
                selectedTab = newTab
                viewModel.workshopInitialTab = nil
            }
        }
    }

    private var topHeader: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Label("ROM Workshop", systemImage: "wrench.and.screwdriver.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AmigaTheme.heroGradient)

                if let workingData {
                    Text("\(sourceName) · \(ByteCountFormatter.string(fromByteCount: Int64(workingData.count), countStyle: .file))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if let checksum = inspection?.checksum {
                    HStack(spacing: 5) {
                        Image(systemName: checksum.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        Text(checksum.isValid ? "Checksum valid" : "Checksum invalid")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background((checksum.isValid ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                    .foregroundStyle(checksum.isValid ? .green : .orange)
                }

                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                Picker("Mode", selection: $selectedTab) {
                    ForEach(WorkshopTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 480)

                Spacer()

                Button("Load ROM…", systemImage: "folder") { loadROMFromPanel() }
                    .buttonStyle(.bordered)

                Button("Undo", systemImage: "arrow.uturn.backward") { undo() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .disabled(undoStack.isEmpty)
                    .help("Undo")

                Button("Redo", systemImage: "arrow.uturn.forward") { redo() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .disabled(redoStack.isEmpty)
                    .help("Redo")

                if originalData != nil && workingData != originalData {
                    Button("Reset") { resetToOriginal() }
                        .buttonStyle(.bordered)
                }

                Button("Test in Emulator", systemImage: "play.fill") { testInEmulator() }
                    .buttonStyle(.bordered)
                    .disabled(workingData == nil)

                Button("Export ROM…", systemImage: "square.and.arrow.down") { exportWorkingROM() }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)
                    .disabled(workingData == nil)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(AmigaTheme.backgroundTop.opacity(0.35))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Load a ROM to Edit", systemImage: "wrench.and.screwdriver")
        } description: {
            Text("Drop a .rom, .bin, or .zip file here, open any on-disk ROM from the catalog, or switch to Module Builder to assemble from scratch.")
        } actions: {
            HStack(spacing: 12) {
                Button("Load ROM File…") { loadROMFromPanel() }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)
                Button("Join HI + LO Chips…") { joinHILOFromPanels() }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Tab 1: EPROM Prep

    private var epromTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let info = inspection {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Current Image", systemImage: "cpu")
                            .font(.headline)
                            .foregroundStyle(AmigaTheme.accentCyan)
                        LabeledContent("Encoding") { Text(info.encoding.label) }
                        LabeledContent("Size") { Text("\(info.byteCount) bytes") }
                        if let header = info.header {
                            LabeledContent("Header") { Text("\(header.versionString) · \(header.romSizeLabel)") }
                        }
                        LabeledContent("MD5") { Text(info.md5).font(.caption.monospaced()).textSelection(.enabled) }
                        LabeledContent("CRC32") { Text(info.crc32).font(.caption.monospaced()).textSelection(.enabled) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                actionCard(
                    title: "Repair Amiga Checksum",
                    detail: "Recalculates the native 32-bit end-around-carry checksum at end − $18.",
                    symbol: "checkmark.seal",
                    tint: .green
                ) {
                    applyTransform("Repaired native Amiga checksum.") { try ROMWorkshopEngine.repairAmigaChecksum($0) }
                }

                actionCard(
                    title: "16-bit Byte-Swap",
                    detail: "Swap even/odd bytes in every 16-bit word for EPROM programmers (XGecu/TL866) or emulators.",
                    symbol: "arrow.left.arrow.right",
                    tint: AmigaTheme.accentCyan
                ) {
                    applyTransform("Applied 16-bit byte-swap.") { ROMWorkshopEngine.byteSwap16($0) }
                }

                actionCard(
                    title: "Double 256 KB → 512 KB",
                    detail: "Mirrors a Kickstart 1.2/1.3 image twice for burning onto 27C400 / 27C4096 EPROMs.",
                    symbol: "doc.on.doc",
                    tint: AmigaTheme.accentOrange
                ) {
                    applyTransform("Doubled ROM image to 512 KB.") { try ROMWorkshopEngine.double256To512($0) }
                }

                actionCard(
                    title: "Split → HI (U6A) + LO (U6B)",
                    detail: "Splits a 32-bit Kickstart ROM into paired 16-bit chip images for A1200/A3000/A4000 hardware.",
                    symbol: "rectangle.split.2x1",
                    tint: AmigaTheme.accentMagenta
                ) {
                    splitAndExportHILO()
                }

                actionCard(
                    title: "Join HI + LO → Single ROM",
                    detail: "Interleaves two 16-bit chip dumps back into a single emulator-ready Kickstart ROM.",
                    symbol: "rectangle.inset.filled.on.rectangle",
                    tint: AmigaTheme.accentCyan
                ) {
                    joinHILOFromPanels()
                }

                actionCard(
                    title: "Decrypt Cloanto ROM",
                    detail: "Decrypts an AMIROMTYPE1 image using your local rom.key file.",
                    symbol: "lock.open",
                    tint: .yellow
                ) {
                    decryptCloantoWithKeyPanel()
                }
            }
        }
    }

    // MARK: - Tab 2: Patch & Hex

    private var patchHexTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("IPS & BPS Binary Patches", systemImage: "bandage")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentOrange)
                    HStack(spacing: 12) {
                        Button("Apply .ips / .bps Patch…") { applyPatchFromPanel() }
                            .buttonStyle(.borderedProminent)
                            .tint(AmigaTheme.accentOrange)
                        Button("Export .ips Patch…") { exportIPSPatch() }
                            .buttonStyle(.bordered)
                            .disabled(originalData == nil || workingData == nil || originalData == workingData)
                        Toggle("Auto-repair checksum", isOn: $autoRepairChecksum)
                            .toggleStyle(.switch)
                            .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Bounded String Editor", systemImage: "textformat")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentCyan)

                    HStack {
                        TextField("Search ASCII strings", text: $stringQuery)
                            .textFieldStyle(.roundedBorder)
                        Button("Scan") {
                            if let workingData {
                                foundStrings = ROMWorkshopEngine.searchStrings(in: workingData, query: stringQuery, minLength: 4, limit: 150)
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    if !foundStrings.isEmpty {
                        List(foundStrings, selection: Binding(
                            get: { selectedString?.id },
                            set: { id in
                                selectedString = foundStrings.first { $0.id == id }
                                replacementString = selectedString?.value ?? ""
                            }
                        )) { occ in
                            HStack {
                                Text(occ.offsetHex)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 68, alignment: .leading)
                                Text(occ.value)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                Text("\(occ.maxByteLength) B")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(occ.id)
                        }
                        .frame(height: 150)
                        .listStyle(.inset)
                    }

                    if let sel = selectedString {
                        let used = replacementString.utf8.count
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Editing \(sel.offsetHex)")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(used) / \(sel.maxByteLength) bytes")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(used > sel.maxByteLength ? .red : .secondary)
                            }
                            HStack {
                                TextField("Replacement ASCII text", text: $replacementString)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.body.monospaced())
                                Button("Apply") {
                                    applyTransform("Updated string at \(sel.offsetHex).") { data in
                                        var next = try ROMWorkshopEngine.replaceString(
                                            in: data,
                                            at: sel.offset,
                                            maxByteLength: sel.maxByteLength,
                                            with: replacementString,
                                            padWithNull: sel.isNullTerminated
                                        )
                                        if autoRepairChecksum, next.count >= 65_536 && next.count % 4 == 0 {
                                            next = try ROMWorkshopEngine.repairAmigaChecksum(next)
                                        }
                                        return next
                                    }
                                    if let workingData {
                                        foundStrings = ROMWorkshopEngine.searchStrings(in: workingData, query: stringQuery, minLength: 4, limit: 150)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(AmigaTheme.accentOrange)
                                .disabled(used > sel.maxByteLength)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Hex Patcher", systemImage: "number.square")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentMagenta)
                    HStack(spacing: 12) {
                        TextField("Offset (e.g. 0x10)", text: $hexOffsetInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                            .frame(width: 150)
                        TextField("Hex bytes (e.g. 4E 71 4E 71)", text: $hexBytesInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                        Button("Write Bytes") {
                            guard let offset = parseHexOffset(hexOffsetInput) else {
                                showStatus("Invalid hex offset.", isError: true)
                                return
                            }
                            applyTransform("Wrote hex bytes at $\(String(format: "%06X", offset)).") { data in
                                var next = try ROMWorkshopEngine.writeHexBytes(in: data, at: offset, hexString: hexBytesInput)
                                if autoRepairChecksum, next.count >= 65_536 && next.count % 4 == 0 {
                                    next = try ROMWorkshopEngine.repairAmigaChecksum(next)
                                }
                                return next
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let byteDiff {
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Live Diff vs Original", systemImage: "waveform.path.ecg")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Text(String(format: "%d differing bytes (%.3f%%)", byteDiff.differingBytes, byteDiff.percentDifferent))
                            .font(.subheadline)
                        ForEach(byteDiff.changedRanges.prefix(12)) { range in
                            Text(range.rangeLabel)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Tab 3: Module Builder

    private var builderTab: some View {
        let issues = ROMBuilderEngine.validate(
            baseROM: workingData,
            layout: builderLayout,
            removedResidentOffsets: removedResidentOffsets,
            addedModules: addedModules
        )
        let addedBytes = addedModules.reduce(0) { $0 + $1.hunkData.count }
        let slack = workingData.map { ROMBuilderEngine.trailingFreeSpace(in: $0).freeBytes } ?? (builderLayout.totalBytes - 0x118)
        let capacity = builderLayout == .extended1MB ? (524_288 - 0x118) : max(1, slack)
        let ratio = min(1.0, Double(addedBytes) / Double(max(1, capacity)))

        return VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Custom Kickstart Layout", systemImage: "square.stack.3d.up")
                            .font(.headline)
                            .foregroundStyle(AmigaTheme.accentOrange)
                        Spacer()
                        Picker("Layout", selection: $builderLayout) {
                            ForEach(ROMLayoutPreset.allCases) { layout in
                                Text(layout.title).tag(layout)
                            }
                        }
                        .frame(width: 260)
                    }

                    HStack(spacing: 12) {
                        LabeledContent("Version") {
                            TextField("40", text: $romVersionInput)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 56)
                        }
                        LabeledContent("Revision") {
                            TextField("68", text: $romRevisionInput)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 56)
                        }
                        Spacer()
                        Text("Added: \(addedBytes / 1024) KB / \(capacity / 1024) KB free")
                            .font(.caption.monospaced())
                            .foregroundStyle(addedBytes > capacity ? .red : .secondary)
                    }

                    ProgressView(value: ratio)
                        .tint(addedBytes > capacity ? .red : AmigaTheme.accentCyan)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !issues.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Pre-Flight Checks", systemImage: "exclamationmark.shield")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        ForEach(issues) { issue in
                            HStack(spacing: 8) {
                                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(issue.severity == .error ? .red : .orange)
                                Text(issue.message)
                                    .font(.caption)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let residents = inspection?.residents, !residents.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Base ROM Resident Modules (\(residents.count))", systemImage: "memorychip")
                            .font(.headline)
                            .foregroundStyle(AmigaTheme.accentMagenta)
                        ForEach(residents) { mod in
                            let stripped = removedResidentOffsets.contains(mod.offset)
                            HStack(spacing: 8) {
                                Text(mod.addressHex)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 66, alignment: .leading)
                                Text(mod.name)
                                    .font(.caption.weight(.semibold).monospaced())
                                    .strikethrough(stripped)
                                    .foregroundStyle(stripped ? .secondary : .primary)
                                Text("v\(mod.version)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AmigaTheme.accentCyan)
                                Spacer()
                                Button("Extract") { extractResidentModule(mod) }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                Button(stripped ? "Restore" : "Strip") {
                                    if stripped {
                                        removedResidentOffsets.remove(mod.offset)
                                    } else {
                                        removedResidentOffsets.insert(mod.offset)
                                    }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                                .foregroundStyle(stripped ? .green : .orange)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Injected AmigaDOS Hunk Modules (\(addedModules.count))", systemImage: "plus.square.on.square")
                            .font(.headline)
                            .foregroundStyle(AmigaTheme.accentCyan)
                        Spacer()
                        Button("Add Module…", systemImage: "plus") { addHunkModuleFromPanel() }
                            .buttonStyle(.bordered)
                    }

                    if addedModules.isEmpty {
                        Text("Add .library, .device, or filesystem hunk binaries to relocate and inject into the build.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(addedModules) { module in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(module.name)
                                        .font(.caption.weight(.semibold).monospaced())
                                    Text("\(module.hunkData.count) bytes · \(module.detectedInfo)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove", systemImage: "trash") {
                                    addedModules.removeAll { $0.id == module.id }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        Button("Build Custom ROM", systemImage: "hammer.fill") { buildCustomROM() }
                            .buttonStyle(.borderedProminent)
                            .tint(AmigaTheme.accentOrange)
                        if lastBuildOutput?.extendedHalfData != nil {
                            Button("Export 1 MB Extended + Standard Pair…") { exportExtendedPair() }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Helpers & Actions

    private func actionCard(title: String, detail: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .foregroundStyle(tint)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Run", action: action)
                    .buttonStyle(.bordered)
                    .disabled(workingData == nil && title != "Join HI + LO → Single ROM")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func statusBanner(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(message)
                .font(.caption)
            Spacer()
            Button("Dismiss") { statusMessage = nil }
                .buttonStyle(.borderless)
                .font(.caption2)
        }
        .padding(10)
        .background((isError ? Color.red : Color.green).opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
    }

    private func showStatus(_ message: String, isError: Bool = false) {
        statusMessage = message
        isErrorStatus = isError
    }

    private func loadInitialIfNeeded() {
        if let tab = viewModel.workshopInitialTab {
            selectedTab = tab
            viewModel.workshopInitialTab = nil
        }
        if let data = viewModel.workshopInitialData {
            load(data: data, name: viewModel.workshopInitialName ?? "rom.bin")
        } else if let url = viewModel.workshopInitialURL, let data = try? Data(contentsOf: url) {
            load(data: data, name: url.lastPathComponent)
        }
    }

    private func load(data: Data, name: String) {
        sourceName = name
        originalData = data
        workingData = data
        undoStack.removeAll()
        redoStack.removeAll()
        removedResidentOffsets.removeAll()
        lastBuildOutput = nil
        if data.count == 262_144 {
            builderLayout = .kickstart256KB
        } else if data.count == 1_048_576 {
            builderLayout = .extended1MB
        } else {
            builderLayout = .kickstart512KB
        }
        if let header = ROMBinaryInspector.inspect(data: data).header {
            romVersionInput = String(header.romVersion)
            romRevisionInput = String(header.romRevision)
        }
        foundStrings = ROMWorkshopEngine.searchStrings(in: data, query: stringQuery, minLength: 4, limit: 100)
        showStatus("Loaded \(name) (\(data.count) bytes).")
    }

    private func applyTransform(_ successMessage: String, transform: (Data) throws -> Data) {
        guard let current = workingData else { return }
        do {
            let updated = try transform(current)
            undoStack.append(current)
            redoStack.removeAll()
            lastEditWasCoalesced = false
            workingData = updated
            showStatus(successMessage)
        } catch {
            showStatus(error.localizedDescription, isError: true)
        }
    }

    private func commitBootScreenROM(_ newData: Data, message: String, coalesceUndo: Bool) {
        guard let current = workingData else { return }
        if newData == current {
            showStatus(message)
            return
        }
        if !(coalesceUndo && lastEditWasCoalesced) {
            undoStack.append(current)
        }
        lastEditWasCoalesced = coalesceUndo
        redoStack.removeAll()
        workingData = newData
        showStatus(message)
    }

    private func undo() {
        guard let previous = undoStack.popLast(), let current = workingData else { return }
        redoStack.append(current)
        lastEditWasCoalesced = false
        workingData = previous
        showStatus("Undid last edit.")
    }

    private func redo() {
        guard let next = redoStack.popLast(), let current = workingData else { return }
        undoStack.append(current)
        lastEditWasCoalesced = false
        workingData = next
        showStatus("Redid edit.")
    }

    private func resetToOriginal() {
        guard let originalData else { return }
        if let current = workingData {
            undoStack.append(current)
        }
        lastEditWasCoalesced = false
        workingData = originalData
        removedResidentOffsets.removeAll()
        showStatus("Reset working buffer to original ROM.")
    }

    private func parseHexOffset(_ raw: String) -> Int? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
            .replacingOccurrences(of: "$", with: "")
        return Int(cleaned, radix: 16)
    }

    private func loadROMFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if url.pathExtension.lowercased() == "zip" {
                if let entry = ZIPArchiveReader.extractFirmwareEntries(from: url).first {
                    load(data: entry.data, name: (entry.name as NSString).lastPathComponent)
                } else {
                    showStatus("No firmware file found inside \(url.lastPathComponent).", isError: true)
                }
            } else if let data = try? Data(contentsOf: url) {
                load(data: data, name: url.lastPathComponent)
            }
        }
    }

    private func exportWorkingROM() {
        guard let workingData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = sourceName.isEmpty ? "modified.rom" : "modified-\(sourceName)"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try workingData.write(to: url, options: .atomic)
                showStatus("Exported \(url.lastPathComponent).")
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func testInEmulator() {
        guard let workingData else { return }
        do {
            let msg = try EmulatorLauncher.stageAndLaunch(romData: workingData, fileName: "test-\(sourceName)")
            showStatus(msg)
        } catch {
            showStatus(error.localizedDescription, isError: true)
        }
    }

    private func splitAndExportHILO() {
        guard let workingData else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export HI + LO Here"
        panel.begin { response in
            guard response == .OK, let dir = panel.url else { return }
            do {
                let pair = try ROMWorkshopEngine.split32BitToHILO(workingData)
                let base = (sourceName as NSString).deletingPathExtension
                try pair.hi.write(to: dir.appendingPathComponent("\(base)-HI-U6A.bin"), options: .atomic)
                try pair.lo.write(to: dir.appendingPathComponent("\(base)-LO-U6B.bin"), options: .atomic)
                showStatus("Exported \(base)-HI-U6A.bin and \(base)-LO-U6B.bin.")
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func joinHILOFromPanels() {
        let hiPanel = NSOpenPanel()
        hiPanel.message = "Select HI (U6A / even) 16-bit ROM chip file"
        hiPanel.canChooseFiles = true
        hiPanel.canChooseDirectories = false
        hiPanel.begin { response in
            guard response == .OK, let hiURL = hiPanel.url else { return }
            let loPanel = NSOpenPanel()
            loPanel.message = "Select LO (U6B / odd) 16-bit ROM chip file"
            loPanel.canChooseFiles = true
            loPanel.canChooseDirectories = false
            loPanel.begin { loResponse in
                guard loResponse == .OK, let loURL = loPanel.url else { return }
                do {
                    let joined = try ROMWorkshopEngine.joinHILO(hi: Data(contentsOf: hiURL), lo: Data(contentsOf: loURL))
                    load(data: joined, name: "joined.rom")
                    showStatus("Joined HI + LO chips into \(joined.count)-byte ROM.")
                } catch {
                    showStatus(error.localizedDescription, isError: true)
                }
            }
        }
    }

    private func decryptCloantoWithKeyPanel() {
        guard workingData != nil else { return }
        let panel = NSOpenPanel()
        panel.message = "Select your rom.key file"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let keyURL = panel.url else { return }
            do {
                let key = try Data(contentsOf: keyURL)
                applyTransform("Decrypted Cloanto ROM image.") { try ROMWorkshopEngine.decryptCloanto($0, romKey: key) }
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func applyPatchFromPanel() {
        guard workingData != nil else { return }
        let panel = NSOpenPanel()
        panel.message = "Select an .ips or .bps patch file"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let patchURL = panel.url else { return }
            do {
                let patchData = try Data(contentsOf: patchURL)
                let ext = patchURL.pathExtension.lowercased()
                applyTransform("Applied \(patchURL.lastPathComponent).") { data in
                    var patched = ext == "bps"
                        ? try ROMWorkshopEngine.applyBPS(patch: patchData, to: data)
                        : try ROMWorkshopEngine.applyIPS(patch: patchData, to: data)
                    if autoRepairChecksum, patched.count >= 65_536 && patched.count % 4 == 0 {
                        patched = try ROMWorkshopEngine.repairAmigaChecksum(patched)
                    }
                    return patched
                }
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func exportIPSPatch() {
        guard let originalData, let workingData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\((sourceName as NSString).deletingPathExtension).ips"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let patch = try ROMWorkshopEngine.createIPS(from: originalData, to: workingData)
                try patch.write(to: url, options: .atomic)
                showStatus("Exported IPS patch (\(patch.count) bytes).")
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func extractResidentModule(_ module: ROMResidentModule) {
        guard let workingData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(module.name)-v\(module.version).bin"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let slice = try ROMBuilderEngine.extractResident(module: module, from: workingData)
                try slice.write(to: url, options: .atomic)
                showStatus("Extracted \(module.name) (\(slice.count) bytes).")
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func addHunkModuleFromPanel() {
        let panel = NSOpenPanel()
        panel.message = "Select an AmigaDOS hunk module (.library, .device, filesystem)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.begin { response in
            guard response == .OK else { return }
            for url in panel.urls {
                guard let data = try? Data(contentsOf: url) else { continue }
                let info = AmigaHunkRelocator.isHunkFile(data) ? "AmigaDOS Hunk" : "Not a Hunk file"
                addedModules.append(BuilderModuleInput(name: url.lastPathComponent, fileURL: url, hunkData: data, detectedInfo: info))
            }
        }
    }

    private func buildCustomROM() {
        do {
            let ver = UInt16(romVersionInput) ?? 40
            let rev = UInt16(romRevisionInput) ?? 68
            let output = try ROMBuilderEngine.build(
                baseROM: workingData,
                layout: builderLayout,
                removedResidentOffsets: removedResidentOffsets,
                addedModules: addedModules,
                romVersion: ver,
                romRevision: rev
            )
            if let current = workingData { undoStack.append(current) }
            workingData = output.romData
            if sourceName.isEmpty { sourceName = "custom-\(builderLayout.rawValue).rom" }
            lastBuildOutput = output
            showStatus("Built custom ROM (\(output.romData.count) bytes, \(output.injectedModules.count) injected resident module(s)).")
        } catch {
            showStatus(error.localizedDescription, isError: true)
        }
    }

    private func exportExtendedPair() {
        guard let ext = lastBuildOutput?.extendedHalfData, let std = lastBuildOutput?.standardHalfData else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export 1 MB Pair Here"
        panel.begin { response in
            guard response == .OK, let dir = panel.url else { return }
            do {
                try ext.write(to: dir.appendingPathComponent("custom-extended-E00000.rom"), options: .atomic)
                try std.write(to: dir.appendingPathComponent("custom-standard-F80000.rom"), options: .atomic)
                showStatus("Exported custom-extended-E00000.rom and custom-standard-F80000.rom.")
            } catch {
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = item as? URL
            }
            guard let url else { return }
            Task { @MainActor in
                if url.pathExtension.lowercased() == "zip",
                   let entry = ZIPArchiveReader.extractFirmwareEntries(from: url).first {
                    load(data: entry.data, name: (entry.name as NSString).lastPathComponent)
                } else if let data = try? Data(contentsOf: url) {
                    load(data: data, name: url.lastPathComponent)
                }
            }
        }
        return true
    }
}
