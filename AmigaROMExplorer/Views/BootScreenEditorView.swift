import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

enum BootScreenTool: String, CaseIterable, Identifiable {
    case move = "Move"
    case drawLine = "Draw Line"
    case floodFill = "Flood Fill"

    var id: String { rawValue }
}

private struct DraggedBootNode: Equatable {
    let opID: UUID
    let pointIndex: Int
}

struct BootScreenEditorView: View {
    let workingData: Data?
    let originalData: Data?
    let sourceName: String
    let autoRepairChecksum: Bool
    let onLoadROM: () -> Void
    let onCommitROM: (_ data: Data, _ message: String, _ coalesceUndo: Bool) -> Void
    let onExportIPS: () -> Void
    let onError: (_ message: String) -> Void

    @State private var document: KickstartBootScreenDocument?
    @State private var originalDocument: KickstartBootScreenDocument?
    @State private var lastAppliedROMData: Data?
    @State private var previewImage: CGImage?

    @State private var selectedTool: BootScreenTool = .move
    @State private var activePen: UInt8 = 2
    @State private var selectedOpID: UUID?
    @State private var drawingOpID: UUID?
    @State private var draggedNode: DraggedBootNode?

    @State private var showNodes = true
    @State private var showTextBitmaps = true
    @State private var aspect4x3 = true

    var body: some View {
        Group {
            if let doc = document {
                editorContent(doc)
            } else {
                unsupportedState
            }
        }
        .onAppear {
            syncFromParentROMs(force: true)
        }
        .onChange(of: workingData) { _, newValue in
            if newValue != lastAppliedROMData {
                syncFromParentROMs(force: true)
            }
        }
        .onChange(of: originalData) { _, _ in
            refreshOriginalDocument()
        }
        .onChange(of: showTextBitmaps) { _, _ in
            refreshPreview()
        }
    }

    private var unsupportedState: some View {
        ContentUnavailableView {
            Label("Kickstart 1.3 Boot Screen Editor", systemImage: "paintpalette")
        } description: {
            Text("Load a Kickstart 1.3 (r34.005) 256 KB ROM or doubled 512 KB copy to edit its 4-color palette and hand-and-disk vector graphics visually. Kickstart 2.x/3.x screens can be customized in Patch & Hex or Module Builder.")
        } actions: {
            Button("Load Kickstart 1.3 ROM…") { onLoadROM() }
                .buttonStyle(.borderedProminent)
                .tint(AmigaTheme.accentOrange)
        }
        .frame(maxWidth: .infinity, minHeight: 340)
    }

    private func editorContent(_ doc: KickstartBootScreenDocument) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            previewCard(doc)

            HStack(alignment: .top, spacing: 16) {
                paletteCard(doc)
                    .frame(minWidth: 300, maxWidth: .infinity)
                vectorsCard(doc)
                    .frame(minWidth: 300, maxWidth: .infinity)
            }
        }
    }

    // MARK: - Live Preview Canvas Card

    private func previewCard(_ doc: KickstartBootScreenDocument) -> some View {
        let aspectRatio: CGFloat = aspect4x3 ? (4.0 / 3.0) : (320.0 / 200.0)
        let vecUsed = doc.vectorEncodedByteCount
        let vecMax = KickstartBootScreenLayout.vectorCapacity
        let bmUsed = doc.bitmapEncodedByteCount
        let bmMax = KickstartBootScreenLayout.bitmapCapacity

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Label(doc.layout.layoutDescription, systemImage: "display")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentCyan)

                    Spacer()

                    Picker("Tool", selection: $selectedTool) {
                        ForEach(BootScreenTool.allCases) { tool in
                            Text(tool.rawValue).tag(tool)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    .onChange(of: selectedTool) { _, newTool in
                        if newTool != .drawLine {
                            drawingOpID = nil
                        }
                    }

                    if selectedTool != .move {
                        penPicker(doc)
                    }

                    if selectedTool == .drawLine && drawingOpID != nil {
                        Button("Finish Stroke") {
                            drawingOpID = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AmigaTheme.accentOrange)
                        .controlSize(.small)
                    }
                }

                HStack(spacing: 16) {
                    Toggle("Nodes", isOn: $showNodes)
                    Toggle("Text Layer", isOn: $showTextBitmaps)
                    Toggle("4:3 CRT", isOn: $aspect4x3)
                    Spacer()
                    budgetPill(label: "Vectors", used: vecUsed, max: vecMax)
                    budgetPill(label: "Bitmaps", used: bmUsed, max: bmMax)
                }
                .toggleStyle(.checkbox)
                .font(.caption)

                HStack {
                    Spacer(minLength: 0)
                    GeometryReader { geo in
                        let canvasSize = geo.size
                        ZStack {
                            if let cg = previewImage {
                                Image(decorative: cg, scale: 1.0)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: canvasSize.width, height: canvasSize.height)
                            } else {
                                Color.black
                            }

                            if showNodes {
                                nodesOverlay(doc: doc, size: canvasSize)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .gesture(canvasGesture(doc: doc, size: canvasSize))
                    }
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxWidth: 720, maxHeight: 460)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Button("Clear Vectors", systemImage: "trash") {
                        clearVectors()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(doc.vectorOps.isEmpty)

                    Button("Clear Text", systemImage: "text.badge.xmark") {
                        clearBitmaps()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(doc.bitmaps.isEmpty)

                    Button("Restore Original", systemImage: "arrow.counterclockwise") {
                        restoreOriginalScreen()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(originalDocument == nil || originalDocument == doc)

                    Spacer()

                    Button("Export SVG…", systemImage: "square.and.arrow.up") {
                        exportSVG()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Import SVG…", systemImage: "square.and.arrow.down") {
                        importSVG()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Export .ips Patch…", systemImage: "bandage") {
                        onExportIPS()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)
                    .controlSize(.small)
                    .disabled(originalData == nil || workingData == nil || originalData == workingData)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func penPicker(_ doc: KickstartBootScreenDocument) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<4, id: \.self) { index in
                let pen = UInt8(index)
                let color = swiftUIColor(doc.palette[index])
                Button {
                    activePen = pen
                } label: {
                    Circle()
                        .fill(color)
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .stroke(activePen == pen ? AmigaTheme.accentOrange : Color.white.opacity(0.45),
                                        lineWidth: activePen == pen ? 2.5 : 1)
                        )
                }
                .buttonStyle(.plain)
                .help("Pen \(index) ($\(doc.palette[index].hexWord))")
            }
        }
    }

    private func budgetPill(label: String, used: Int, max: Int) -> some View {
        let ratio = min(1.0, Double(used) / Double(Swift.max(max, 1)))
        let tint: Color = used > max ? .red : (ratio > 0.85 ? .orange : .green)
        return HStack(spacing: 6) {
            Text(label)
                .foregroundStyle(.secondary)
            Text("\(used) / \(max) B")
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
    }

    private func nodesOverlay(doc: KickstartBootScreenDocument, size: CGSize) -> some View {
        let sx = size.width / CGFloat(KickstartBootScreenLayout.screenWidth)
        let sy = size.height / CGFloat(KickstartBootScreenLayout.screenHeight)

        return Canvas { context, _ in
            for op in doc.vectorOps {
                let isSelected = (op.id == selectedOpID || op.id == drawingOpID)
                let strokeColor = isSelected ? AmigaTheme.accentOrange : Color.white.opacity(0.7)

                if op.kind == .polyline, op.points.count >= 2 {
                    var path = Path()
                    for (i, pt) in op.points.enumerated() {
                        let p = CGPoint(x: (CGFloat(pt.screenX) + 0.5) * sx, y: (CGFloat(pt.screenY) + 0.5) * sy)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    context.stroke(path, with: .color(strokeColor.opacity(isSelected ? 0.9 : 0.3)), lineWidth: isSelected ? 1.5 : 0.75)
                }

                for pt in op.points {
                    let center = CGPoint(x: (CGFloat(pt.screenX) + 0.5) * sx, y: (CGFloat(pt.screenY) + 0.5) * sy)
                    let radius: CGFloat = isSelected ? 4.2 : 2.8
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    if op.kind == .floodFill {
                        let diamond = Path { p in
                            p.move(to: CGPoint(x: center.x, y: center.y - radius - 1))
                            p.addLine(to: CGPoint(x: center.x + radius + 1, y: center.y))
                            p.addLine(to: CGPoint(x: center.x, y: center.y + radius + 1))
                            p.addLine(to: CGPoint(x: center.x - radius - 1, y: center.y))
                            p.closeSubpath()
                        }
                        context.fill(diamond, with: .color(swiftUIColor(doc.palette[Int(op.pen)])))
                        context.stroke(diamond, with: .color(strokeColor), lineWidth: 1.2)
                    } else {
                        context.fill(Path(ellipseIn: rect), with: .color(isSelected ? AmigaTheme.accentOrange : .black.opacity(0.65)))
                        context.stroke(Path(ellipseIn: rect), with: .color(strokeColor), lineWidth: 1)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func canvasGesture(doc: KickstartBootScreenDocument, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let rel = bootPoint(from: value.location, in: size)
                switch selectedTool {
                case .move:
                    if let active = draggedNode {
                        moveNode(active, to: rel)
                    } else if let nearest = nearestNode(in: doc, to: value.startLocation, size: size) {
                        draggedNode = nearest
                        selectedOpID = nearest.opID
                    }
                case .drawLine, .floodFill:
                    break
                }
            }
            .onEnded { value in
                let rel = bootPoint(from: value.location, in: size)
                switch selectedTool {
                case .move:
                    if let active = draggedNode {
                        moveNode(active, to: rel)
                        draggedNode = nil
                        commitCurrentDocument(message: "Moved boot screen vertex.", coalesceUndo: false)
                    }
                case .drawLine:
                    appendPolylinePoint(rel)
                case .floodFill:
                    addFloodFillSeed(rel)
                }
            }
    }

    // MARK: - Palette Card

    private func paletteCard(_ doc: KickstartBootScreenDocument) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("4-Color 12-bit Palette", systemImage: "swatchpalette")
                    .font(.headline)
                    .foregroundStyle(AmigaTheme.accentOrange)

                ForEach(0..<4, id: \.self) { index in
                    let color = doc.palette[index]
                    HStack(spacing: 10) {
                        ColorPicker("", selection: Binding(
                            get: { swiftUIColor(color) },
                            set: { newColor in
                                updatePaletteColor(at: index, to: amigaColor(from: newColor), coalesceUndo: true)
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 28)

                        Text(index == 0 ? "Color 0 (BG)" : "Color \(index)")
                            .font(.subheadline)
                            .frame(width: 92, alignment: .leading)

                        Text("$\(color.hexWord)")
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .leading)

                        Spacer()

                        nibbleStepper("R", value: color.r) { val in
                            var c = color; c.r = val
                            updatePaletteColor(at: index, to: c, coalesceUndo: true)
                        }
                        nibbleStepper("G", value: color.g) { val in
                            var c = color; c.g = val
                            updatePaletteColor(at: index, to: c, coalesceUndo: true)
                        }
                        nibbleStepper("B", value: color.b) { val in
                            var c = color; c.b = val
                            updatePaletteColor(at: index, to: c, coalesceUndo: true)
                        }
                    }
                }

                Divider().opacity(0.3)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Presets")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                        if let orig = originalDocument {
                            presetButton(name: "Original", colors: orig.palette)
                        }
                        ForEach(BootScreenPalettePreset.presets) { preset in
                            presetButton(name: preset.name, colors: preset.colors)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func nibbleStepper(_ label: String, value: UInt8, onChange: @escaping (UInt8) -> Void) -> some View {
        HStack(spacing: 2) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(String(format: "%X", value))
                .font(.caption2.monospaced())
                .frame(width: 11)
            Stepper("", value: Binding(
                get: { Int(value) },
                set: { onChange(UInt8(max(0, min(15, $0)))) }
            ), in: 0...15)
            .labelsHidden()
            .controlSize(.mini)
        }
    }

    private func presetButton(name: String, colors: [AmigaColor12]) -> some View {
        Button {
            applyPalettePreset(name: name, colors: colors)
        } label: {
            HStack(spacing: 5) {
                HStack(spacing: 2) {
                    ForEach(0..<min(4, colors.count), id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swiftUIColor(colors[i]))
                            .frame(width: 8, height: 10)
                    }
                }
                Text(name)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - Vector Operations Card

    private func vectorsCard(_ doc: KickstartBootScreenDocument) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Vector Operations", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentMagenta)
                    Spacer()
                    Text("\(doc.vectorOps.count) ops")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                if doc.vectorOps.isEmpty {
                    Text("No vector strokes. Switch to Draw Line or Flood Fill, or import an SVG.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(doc.vectorOps) { op in
                                let isSelected = (op.id == selectedOpID || op.id == drawingOpID)
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(swiftUIColor(doc.palette[Int(op.pen)]))
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 0.75))

                                    Text(op.kind == .polyline ? "Line" : "Fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 32, alignment: .leading)

                                    Text(op.kind == .polyline ? "\(op.points.count) pts" : "\(op.points.count) seeds")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)

                                    Spacer()

                                    Text("\(op.encodedByteCount) B")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)

                                    Button {
                                        deleteOp(op.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Delete operation")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    isSelected ? AmigaTheme.accentOrange.opacity(0.2) : Color.white.opacity(0.03),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedOpID = op.id
                                }
                            }
                        }
                    }
                    .frame(height: 185)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Actions & Sync

    private func syncFromParentROMs(force: Bool) {
        refreshOriginalDocument()
        guard let workingData else {
            document = nil
            previewImage = nil
            lastAppliedROMData = nil
            return
        }
        guard force || document == nil else { return }
        if let extracted = try? KickstartBootScreenEngine.extract(from: workingData) {
            document = extracted
            lastAppliedROMData = workingData
            drawingOpID = nil
            if let sel = selectedOpID, !extracted.vectorOps.contains(where: { $0.id == sel }) {
                selectedOpID = nil
            }
            refreshPreview()
        } else {
            document = nil
            previewImage = nil
            lastAppliedROMData = nil
        }
    }

    private func refreshOriginalDocument() {
        if let originalData, let orig = try? KickstartBootScreenEngine.extract(from: originalData) {
            originalDocument = orig
        } else {
            originalDocument = nil
        }
    }

    private func refreshPreview() {
        guard let document else {
            previewImage = nil
            return
        }
        previewImage = KickstartBootScreenEngine.renderCGImage(document, includeVectors: true, includeBitmaps: showTextBitmaps)
    }

    private func commitCurrentDocument(message: String, coalesceUndo: Bool) {
        guard let document, let workingData else { return }
        do {
            let next = try KickstartBootScreenEngine.apply(document, to: workingData, repairChecksum: autoRepairChecksum)
            lastAppliedROMData = next
            refreshPreview()
            onCommitROM(next, message, coalesceUndo)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func updatePaletteColor(at index: Int, to color: AmigaColor12, coalesceUndo: Bool) {
        guard var doc = document, index >= 0, index < 4, doc.palette[index] != color else { return }
        doc.palette[index] = color
        document = doc
        commitCurrentDocument(message: "Updated boot screen color \(index) ($\(color.hexWord)).", coalesceUndo: coalesceUndo)
    }

    private func applyPalettePreset(name: String, colors: [AmigaColor12]) {
        guard var doc = document, colors.count == 4 else { return }
        doc.palette = colors
        document = doc
        commitCurrentDocument(message: "Applied '\(name)' boot screen palette.", coalesceUndo: false)
    }

    private func appendPolylinePoint(_ point: BootPoint) {
        guard var doc = document else { return }
        let previous = doc
        if let id = drawingOpID, let idx = doc.vectorOps.firstIndex(where: { $0.id == id && $0.kind == .polyline }) {
            doc.vectorOps[idx].points.append(point)
        } else {
            let newOp = BootScreenVectorOp(kind: .polyline, pen: activePen, points: [point])
            doc.vectorOps.append(newOp)
            drawingOpID = newOp.id
            selectedOpID = newOp.id
        }
        guard doc.vectorEncodedByteCount <= KickstartBootScreenLayout.vectorCapacity else {
            document = previous
            onError(KickstartBootScreenError.vectorOverflow(actual: doc.vectorEncodedByteCount, max: KickstartBootScreenLayout.vectorCapacity).localizedDescription)
            return
        }
        document = doc
        commitCurrentDocument(message: "Added vertex to boot screen stroke.", coalesceUndo: false)
    }

    private func addFloodFillSeed(_ point: BootPoint) {
        guard var doc = document else { return }
        let previous = doc
        if let id = selectedOpID,
           let idx = doc.vectorOps.firstIndex(where: { $0.id == id && $0.kind == .floodFill && $0.pen == activePen }) {
            doc.vectorOps[idx].points.append(point)
        } else if let lastIdx = doc.vectorOps.indices.last,
                  doc.vectorOps[lastIdx].kind == .floodFill,
                  doc.vectorOps[lastIdx].pen == activePen {
            doc.vectorOps[lastIdx].points.append(point)
            selectedOpID = doc.vectorOps[lastIdx].id
        } else {
            let newOp = BootScreenVectorOp(kind: .floodFill, pen: activePen, points: [point])
            doc.vectorOps.append(newOp)
            selectedOpID = newOp.id
        }
        guard doc.vectorEncodedByteCount <= KickstartBootScreenLayout.vectorCapacity else {
            document = previous
            onError(KickstartBootScreenError.vectorOverflow(actual: doc.vectorEncodedByteCount, max: KickstartBootScreenLayout.vectorCapacity).localizedDescription)
            return
        }
        document = doc
        commitCurrentDocument(message: "Added flood-fill seed (pen \(activePen)).", coalesceUndo: false)
    }

    private func moveNode(_ node: DraggedBootNode, to point: BootPoint) {
        guard var doc = document,
              let idx = doc.vectorOps.firstIndex(where: { $0.id == node.opID }),
              node.pointIndex >= 0, node.pointIndex < doc.vectorOps[idx].points.count else { return }
        doc.vectorOps[idx].points[node.pointIndex] = point
        document = doc
        refreshPreview()
    }

    private func deleteOp(_ id: UUID) {
        guard var doc = document else { return }
        doc.vectorOps.removeAll { $0.id == id }
        if selectedOpID == id { selectedOpID = nil }
        if drawingOpID == id { drawingOpID = nil }
        document = doc
        commitCurrentDocument(message: "Deleted vector operation.", coalesceUndo: false)
    }

    private func clearVectors() {
        guard var doc = document else { return }
        doc.vectorOps.removeAll()
        selectedOpID = nil
        drawingOpID = nil
        document = doc
        commitCurrentDocument(message: "Cleared boot screen vector operations.", coalesceUndo: false)
    }

    private func clearBitmaps() {
        guard var doc = document else { return }
        doc.bitmaps.removeAll()
        document = doc
        commitCurrentDocument(message: "Cleared boot screen text bitmaps.", coalesceUndo: false)
    }

    private func restoreOriginalScreen() {
        guard let originalDocument else { return }
        document = originalDocument
        selectedOpID = nil
        drawingOpID = nil
        commitCurrentDocument(message: "Restored original boot screen palette and artwork.", coalesceUndo: false)
    }

    private func exportSVG() {
        guard let document else { return }
        let svg = KickstartBootScreenEngine.exportSVG(document)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        let base = (sourceName as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(base.isEmpty ? "kick13" : base)-boot-logo.svg"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Data(svg.utf8).write(to: url, options: .atomic)
                onCommitROM(lastAppliedROMData ?? workingData ?? Data(), "Exported \(url.lastPathComponent).", false)
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    private func importSVG() {
        guard let currentDoc = document else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.svg]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                let updated = try KickstartBootScreenEngine.importSVG(data, into: currentDoc)
                document = updated
                selectedOpID = nil
                drawingOpID = nil
                commitCurrentDocument(message: "Imported \(url.lastPathComponent) (\(updated.vectorEncodedByteCount)/\(KickstartBootScreenLayout.vectorCapacity) B).", coalesceUndo: false)
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    // MARK: - Coordinate & Color Helpers

    private func bootPoint(from location: CGPoint, in size: CGSize) -> BootPoint {
        let sx = Int((location.x / Swift.max(size.width, 1) * CGFloat(KickstartBootScreenLayout.screenWidth)).rounded(.down))
        let sy = Int((location.y / Swift.max(size.height, 1) * CGFloat(KickstartBootScreenLayout.screenHeight)).rounded(.down))
        return BootPoint(clampingX: sx - KickstartBootScreenLayout.originX, y: sy - KickstartBootScreenLayout.originY)
    }

    private func nearestNode(in doc: KickstartBootScreenDocument, to location: CGPoint, size: CGSize) -> DraggedBootNode? {
        let sx = size.width / CGFloat(KickstartBootScreenLayout.screenWidth)
        let sy = size.height / CGFloat(KickstartBootScreenLayout.screenHeight)
        let threshold: CGFloat = 11.0
        var best: (DraggedBootNode, CGFloat)?

        for op in doc.vectorOps {
            for (ptIdx, pt) in op.points.enumerated() {
                let cx = (CGFloat(pt.screenX) + 0.5) * sx
                let cy = (CGFloat(pt.screenY) + 0.5) * sy
                let dist = hypot(cx - location.x, cy - location.y)
                if dist <= threshold, best == nil || dist < best!.1 {
                    best = (DraggedBootNode(opID: op.id, pointIndex: ptIdx), dist)
                }
            }
        }
        return best?.0
    }

    private func swiftUIColor(_ color: AmigaColor12) -> Color {
        let c = color.rgb8
        return Color(.sRGB, red: Double(c.r) / 255.0, green: Double(c.g) / 255.0, blue: Double(c.b) / 255.0, opacity: 1.0)
    }

    private func amigaColor(from color: Color) -> AmigaColor12 {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.black
        let r8 = UInt8(max(0, min(255, Int((nsColor.redComponent * 255.0).rounded()))))
        let g8 = UInt8(max(0, min(255, Int((nsColor.greenComponent * 255.0).rounded()))))
        let b8 = UInt8(max(0, min(255, Int((nsColor.blueComponent * 255.0).rounded()))))
        return AmigaColor12(r8: r8, g8: g8, b8: b8)
    }
}
