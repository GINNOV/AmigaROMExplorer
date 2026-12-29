import CoreGraphics
import Foundation

// MARK: - Errors

enum KickstartBootScreenError: LocalizedError, Equatable {
    case unsupportedROM
    case invalidPaletteCount(Int)
    case vectorOverflow(actual: Int, max: Int)
    case bitmapOverflow(actual: Int, max: Int)
    case invalidSVG(String)
    case tooManyColors(actual: Int, max: Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedROM:
            "Visual boot screen editing requires a Kickstart 1.3 (r34.005) 256 KB ROM or doubled 512 KB copy."
        case .invalidPaletteCount(let count):
            "Kickstart 1.3 boot screen expects 4 palette colors (got \(count))."
        case .vectorOverflow(let actual, let max):
            "Vector stream is \(actual) bytes, exceeding the \(max)-byte Kickstart 1.3 limit."
        case .bitmapOverflow(let actual, let max):
            "Bitmap stream is \(actual) bytes, exceeding the \(max)-byte Kickstart 1.3 limit."
        case .invalidSVG(let reason):
            "Could not import SVG: \(reason)"
        case .tooManyColors(let actual, let max):
            "SVG uses \(actual) distinct colors; Kickstart 1.3 supports at most \(max)."
        }
    }
}

// MARK: - Layout & Palette Types

struct KickstartBootScreenLayout: Equatable, Hashable, Sendable {
    static let screenWidth = 320
    static let screenHeight = 200
    static let originX = 70
    static let originY = 40
    static let maxRelX = 249 // 70 + 249 = 319 (< 0xFE command byte)
    static let maxRelY = 159 // 40 + 159 = 199 (< 0xFE command byte)

    static let singleROMSize = 262_144
    static let doubledROMSize = 524_288
    static let paletteOffset = 0x2872A
    static let paletteByteCount = 8
    static let vectorOffset = 0x289D0
    static let vectorCapacity = 412
    static let bitmapOffset = 0x28B6C
    static let bitmapCapacity = 310

    let isDoubled512KB: Bool
    let romVersion: UInt16
    let romRevision: UInt16

    var layoutDescription: String {
        let base = "Kickstart 1.3 (r\(romVersion).\(String(format: "%03d", romRevision)))"
        return isDoubled512KB ? "\(base) · Doubled 512 KB" : "\(base) · 256 KB"
    }
}

struct AmigaColor12: Equatable, Hashable, Sendable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = min(r, 15)
        self.g = min(g, 15)
        self.b = min(b, 15)
    }

    init(word16: UInt16) {
        self.r = UInt8((word16 >> 8) & 0x0F)
        self.g = UInt8((word16 >> 4) & 0x0F)
        self.b = UInt8(word16 & 0x0F)
    }

    init(r8: UInt8, g8: UInt8, b8: UInt8) {
        self.r = UInt8((Int(r8) * 15 + 127) / 255)
        self.g = UInt8((Int(g8) * 15 + 127) / 255)
        self.b = UInt8((Int(b8) * 15 + 127) / 255)
    }

    var word16: UInt16 {
        (UInt16(r & 0x0F) << 8) | (UInt16(g & 0x0F) << 4) | UInt16(b & 0x0F)
    }

    var rgb8: (r: UInt8, g: UInt8, b: UInt8) {
        ((r & 0x0F) * 17, (g & 0x0F) * 17, (b & 0x0F) * 17)
    }

    var hexWord: String {
        String(format: "%04X", word16)
    }

    var cssHex: String {
        let c = rgb8
        return String(format: "#%02X%02X%02X", c.r, c.g, c.b)
    }

    static func fromCSSHex(_ raw: String) -> AmigaColor12? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "none" || trimmed == "transparent" || trimmed.isEmpty {
            return nil
        }
        if trimmed.hasPrefix("rgb("), trimmed.hasSuffix(")") {
            let body = trimmed.dropFirst(4).dropLast()
            let parts = body.split(separator: ",").compactMap { UInt8($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 3 else { return nil }
            return AmigaColor12(r8: parts[0], g8: parts[1], b8: parts[2])
        }
        let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        if hex.count == 3, let value = UInt16(hex, radix: 16) {
            return AmigaColor12(word16: value)
        }
        if hex.count == 6, let value = UInt32(hex, radix: 16) {
            let r8 = UInt8((value >> 16) & 0xFF)
            let g8 = UInt8((value >> 8) & 0xFF)
            let b8 = UInt8(value & 0xFF)
            return AmigaColor12(r8: r8, g8: g8, b8: b8)
        }
        return nil
    }
}

struct BootScreenPalettePreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let colors: [AmigaColor12]

    static let presets: [BootScreenPalettePreset] = [
        BootScreenPalettePreset(
            id: "midnight",
            name: "Midnight Dark",
            colors: [0x0113, 0x0000, 0x0EEF, 0x038F].map(AmigaColor12.init(word16:))
        ),
        BootScreenPalettePreset(
            id: "amber",
            name: "Amber CRT",
            colors: [0x0100, 0x0420, 0x0FA0, 0x0FD4].map(AmigaColor12.init(word16:))
        ),
        BootScreenPalettePreset(
            id: "green",
            name: "Phosphor Green",
            colors: [0x0010, 0x0030, 0x04F4, 0x09F8].map(AmigaColor12.init(word16:))
        ),
        BootScreenPalettePreset(
            id: "synthwave",
            name: "Synthwave",
            colors: [0x0103, 0x0407, 0x0F4B, 0x04EF].map(AmigaColor12.init(word16:))
        ),
        BootScreenPalettePreset(
            id: "wb2grey",
            name: "WB 2.x Grey",
            colors: [0x0AAA, 0x0000, 0x0FFF, 0x068B].map(AmigaColor12.init(word16:))
        )
    ]
}

// MARK: - Boot Screen Document Model

struct BootPoint: Equatable, Hashable, Sendable {
    var x: UInt8
    var y: UInt8

    init(x: UInt8, y: UInt8) {
        self.x = min(x, UInt8(KickstartBootScreenLayout.maxRelX))
        self.y = min(y, UInt8(KickstartBootScreenLayout.maxRelY))
    }

    init(clampingX rawX: Int, y rawY: Int) {
        let cx = max(0, min(KickstartBootScreenLayout.maxRelX, rawX))
        let cy = max(0, min(KickstartBootScreenLayout.maxRelY, rawY))
        self.x = UInt8(cx)
        self.y = UInt8(cy)
    }

    var screenX: Int { Int(x) + KickstartBootScreenLayout.originX }
    var screenY: Int { Int(y) + KickstartBootScreenLayout.originY }
}

enum BootScreenVectorOpKind: String, Equatable, Hashable, Sendable {
    case polyline
    case floodFill
}

struct BootScreenVectorOp: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var kind: BootScreenVectorOpKind
    var pen: UInt8
    var points: [BootPoint]

    init(id: UUID = UUID(), kind: BootScreenVectorOpKind, pen: UInt8, points: [BootPoint]) {
        self.id = id
        self.kind = kind
        self.pen = pen & 0x03
        self.points = points
    }

    var encodedByteCount: Int {
        points.isEmpty ? 0 : 2 + points.count * 2
    }
}

struct BootScreenBitmap: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var pen: UInt8
    var widthWords: UInt8
    var height: UInt8
    var x: UInt8
    var y: UInt8
    var words: [UInt16]

    init(
        id: UUID = UUID(),
        pen: UInt8,
        widthWords: UInt8,
        height: UInt8,
        x: UInt8,
        y: UInt8,
        words: [UInt16]
    ) {
        self.id = id
        self.pen = pen & 0x03
        self.widthWords = widthWords
        self.height = height
        self.x = x
        self.y = y
        self.words = words
    }

    var encodedByteCount: Int {
        6 + words.count * 2
    }
}

struct KickstartBootScreenDocument: Equatable, Sendable {
    let layout: KickstartBootScreenLayout
    var palette: [AmigaColor12]
    var vectorOps: [BootScreenVectorOp]
    var bitmaps: [BootScreenBitmap]

    var vectorEncodedByteCount: Int {
        vectorOps.reduce(0) { $0 + $1.encodedByteCount } + 2 // FF FF terminator
    }

    var bitmapEncodedByteCount: Int {
        bitmaps.reduce(0) { $0 + $1.encodedByteCount } + 2 // FF FF terminator
    }
}

// MARK: - Engine

enum KickstartBootScreenEngine {
    // MARK: Detection

    static func detect(in romData: Data) -> KickstartBootScreenLayout? {
        let isDoubled: Bool
        let baseData: Data

        if romData.count == KickstartBootScreenLayout.singleROMSize {
            isDoubled = false
            baseData = romData
        } else if romData.count == KickstartBootScreenLayout.doubledROMSize {
            let firstHalf = romData.prefix(KickstartBootScreenLayout.singleROMSize)
            let secondHalf = romData.suffix(KickstartBootScreenLayout.singleROMSize)
            guard firstHalf == secondHalf else { return nil }
            isDoubled = true
            baseData = Data(firstHalf)
        } else {
            return nil
        }

        guard baseData.count >= KickstartBootScreenLayout.bitmapOffset + KickstartBootScreenLayout.bitmapCapacity else {
            return nil
        }

        let magic = readUInt16BE(baseData, at: 0)
        let version = readUInt16BE(baseData, at: 12)
        let revision = readUInt16BE(baseData, at: 14)

        guard magic == 0x1111, version == 34, revision == 5 else {
            return nil
        }

        // Sanity-check that the 4 OCS/ECS 12-bit palette words have zero high nibbles
        for i in 0..<4 {
            let word = readUInt16BE(baseData, at: KickstartBootScreenLayout.paletteOffset + i * 2)
            guard (word & 0xF000) == 0 else { return nil }
        }

        return KickstartBootScreenLayout(
            isDoubled512KB: isDoubled,
            romVersion: version,
            romRevision: revision
        )
    }

    // MARK: Extraction

    static func extract(from romData: Data) throws -> KickstartBootScreenDocument {
        guard let layout = detect(in: romData) else {
            throw KickstartBootScreenError.unsupportedROM
        }
        let base = Data(romData.prefix(KickstartBootScreenLayout.singleROMSize))

        var palette: [AmigaColor12] = []
        palette.reserveCapacity(4)
        for i in 0..<4 {
            let word = readUInt16BE(base, at: KickstartBootScreenLayout.paletteOffset + i * 2)
            palette.append(AmigaColor12(word16: word))
        }

        let vectorOps = parseVectorOps(
            base,
            offset: KickstartBootScreenLayout.vectorOffset,
            length: KickstartBootScreenLayout.vectorCapacity
        )

        let bitmaps = parseBitmaps(
            base,
            offset: KickstartBootScreenLayout.bitmapOffset,
            length: KickstartBootScreenLayout.bitmapCapacity
        )

        return KickstartBootScreenDocument(
            layout: layout,
            palette: palette,
            vectorOps: vectorOps,
            bitmaps: bitmaps
        )
    }

    private static func parseVectorOps(_ data: Data, offset: Int, length: Int) -> [BootScreenVectorOp] {
        let end = min(offset + length, data.count)
        var ops: [BootScreenVectorOp] = []
        var currentKind: BootScreenVectorOpKind?
        var currentPen: UInt8 = 0
        var currentPoints: [BootPoint] = []

        func flush() {
            if let kind = currentKind, !currentPoints.isEmpty {
                ops.append(BootScreenVectorOp(kind: kind, pen: currentPen, points: currentPoints))
            }
            currentPoints = []
        }

        var cursor = offset
        while cursor + 1 < end {
            let a = data[cursor]
            let b = data[cursor + 1]
            cursor += 2

            if a == 0xFF && b == 0xFF {
                flush()
                break
            } else if a == 0xFF {
                flush()
                currentKind = .polyline
                currentPen = b & 0x03
            } else if a == 0xFE {
                flush()
                currentKind = .floodFill
                currentPen = b & 0x03
            } else if currentKind != nil {
                currentPoints.append(BootPoint(x: a, y: b))
            }
        }
        flush()
        return ops
    }

    private static func parseBitmaps(_ data: Data, offset: Int, length: Int) -> [BootScreenBitmap] {
        let end = min(offset + length, data.count)
        var bitmaps: [BootScreenBitmap] = []
        var cursor = offset

        while cursor + 2 <= end {
            let penSigned = Int16(bitPattern: readUInt16BE(data, at: cursor))
            if penSigned < 0 { break }
            guard cursor + 6 <= end else { break }

            let widthWords = data[cursor + 2]
            let height = data[cursor + 3]
            let x = data[cursor + 4]
            let y = data[cursor + 5]
            cursor += 6

            let wordCount = Int(widthWords) * Int(height)
            guard cursor + wordCount * 2 <= end else { break }

            var words: [UInt16] = []
            words.reserveCapacity(wordCount)
            for _ in 0..<wordCount {
                words.append(readUInt16BE(data, at: cursor))
                cursor += 2
            }

            bitmaps.append(
                BootScreenBitmap(
                    pen: UInt8(penSigned & 0x03),
                    widthWords: widthWords,
                    height: height,
                    x: x,
                    y: y,
                    words: words
                )
            )
        }

        return bitmaps
    }

    // MARK: Encoding & Applying

    static func encodeVectors(
        _ ops: [BootScreenVectorOp],
        capacity: Int = KickstartBootScreenLayout.vectorCapacity
    ) throws -> Data {
        var encoded = Data()
        encoded.reserveCapacity(capacity)

        for op in ops where !op.points.isEmpty {
            let opcode: UInt8 = op.kind == .polyline ? 0xFF : 0xFE
            encoded.append(opcode)
            encoded.append(op.pen & 0x03)
            for pt in op.points {
                encoded.append(min(pt.x, 0xFD))
                encoded.append(min(pt.y, 0xFD))
            }
        }
        encoded.append(contentsOf: [0xFF, 0xFF])

        guard encoded.count <= capacity else {
            throw KickstartBootScreenError.vectorOverflow(actual: encoded.count, max: capacity)
        }
        if encoded.count < capacity {
            encoded.append(Data(count: capacity - encoded.count))
        }
        return encoded
    }

    static func encodeBitmaps(
        _ bitmaps: [BootScreenBitmap],
        capacity: Int = KickstartBootScreenLayout.bitmapCapacity
    ) throws -> Data {
        var encoded = Data()
        encoded.reserveCapacity(capacity)

        for bm in bitmaps {
            encoded.append(0x00)
            encoded.append(bm.pen & 0x03)
            encoded.append(bm.widthWords)
            encoded.append(bm.height)
            encoded.append(bm.x)
            encoded.append(bm.y)
            for word in bm.words {
                encoded.append(UInt8((word >> 8) & 0xFF))
                encoded.append(UInt8(word & 0xFF))
            }
        }
        encoded.append(contentsOf: [0xFF, 0xFF])

        guard encoded.count <= capacity else {
            throw KickstartBootScreenError.bitmapOverflow(actual: encoded.count, max: capacity)
        }
        if encoded.count < capacity {
            encoded.append(Data(count: capacity - encoded.count))
        }
        return encoded
    }

    static func apply(
        _ document: KickstartBootScreenDocument,
        to romData: Data,
        repairChecksum: Bool = true
    ) throws -> Data {
        guard let detected = detect(in: romData) else {
            throw KickstartBootScreenError.unsupportedROM
        }
        guard document.palette.count == 4 else {
            throw KickstartBootScreenError.invalidPaletteCount(document.palette.count)
        }

        let vectorBytes = try encodeVectors(document.vectorOps)
        let bitmapBytes = try encodeBitmaps(document.bitmaps)

        var half = Data(romData.prefix(KickstartBootScreenLayout.singleROMSize))

        for (index, color) in document.palette.enumerated() {
            let word = color.word16
            let offset = KickstartBootScreenLayout.paletteOffset + index * 2
            half[offset] = UInt8((word >> 8) & 0xFF)
            half[offset + 1] = UInt8(word & 0xFF)
        }

        half.replaceSubrange(
            KickstartBootScreenLayout.vectorOffset..<(KickstartBootScreenLayout.vectorOffset + KickstartBootScreenLayout.vectorCapacity),
            with: vectorBytes
        )
        half.replaceSubrange(
            KickstartBootScreenLayout.bitmapOffset..<(KickstartBootScreenLayout.bitmapOffset + KickstartBootScreenLayout.bitmapCapacity),
            with: bitmapBytes
        )

        if repairChecksum {
            half = try ROMWorkshopEngine.repairAmigaChecksum(half)
        }

        if detected.isDoubled512KB {
            var doubled = Data(capacity: KickstartBootScreenLayout.doubledROMSize)
            doubled.append(half)
            doubled.append(half)
            return doubled
        }
        return half
    }

    // MARK: Software Renderer (320×200)

    static func renderIndexedPixels(
        _ document: KickstartBootScreenDocument,
        includeVectors: Bool = true,
        includeBitmaps: Bool = true
    ) -> [UInt8] {
        let width = KickstartBootScreenLayout.screenWidth
        let height = KickstartBootScreenLayout.screenHeight
        var pixels = [UInt8](repeating: 0, count: width * height)

        func setPixel(_ x: Int, _ y: Int, pen: UInt8) {
            guard x >= 0, x < width, y >= 0, y < height else { return }
            pixels[y * width + x] = pen & 0x03
        }

        func drawLine(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, pen: UInt8) {
            var cx = x0
            var cy = y0
            let dx = abs(x1 - cx)
            let sx = cx < x1 ? 1 : -1
            let dy = -abs(y1 - cy)
            let sy = cy < y1 ? 1 : -1
            var err = dx + dy

            while true {
                setPixel(cx, cy, pen: pen)
                if cx == x1 && cy == y1 { break }
                let e2 = 2 * err
                if e2 >= dy {
                    err += dy
                    cx += sx
                }
                if e2 <= dx {
                    err += dx
                    cy += sy
                }
            }
        }

        func floodFill(seedX: Int, seedY: Int, pen: UInt8) {
            guard seedX >= 0, seedX < width, seedY >= 0, seedY < height else { return }
            let target = pixels[seedY * width + seedX]
            let replacement = pen & 0x03
            guard target != replacement else { return }

            var stack: [Int] = [seedY * width + seedX]
            stack.reserveCapacity(1024)
            pixels[seedY * width + seedX] = replacement

            while let idx = stack.popLast() {
                let x = idx % width
                let y = idx / width

                if x > 0 {
                    let next = idx - 1
                    if pixels[next] == target {
                        pixels[next] = replacement
                        stack.append(next)
                    }
                }
                if x + 1 < width {
                    let next = idx + 1
                    if pixels[next] == target {
                        pixels[next] = replacement
                        stack.append(next)
                    }
                }
                if y > 0 {
                    let next = idx - width
                    if pixels[next] == target {
                        pixels[next] = replacement
                        stack.append(next)
                    }
                }
                if y + 1 < height {
                    let next = idx + width
                    if pixels[next] == target {
                        pixels[next] = replacement
                        stack.append(next)
                    }
                }
            }
        }

        if includeVectors {
            for op in document.vectorOps {
                switch op.kind {
                case .polyline:
                    if op.points.count == 1 {
                        let p = op.points[0]
                        setPixel(p.screenX, p.screenY, pen: op.pen)
                    } else if op.points.count >= 2 {
                        for i in 0..<(op.points.count - 1) {
                            let a = op.points[i]
                            let b = op.points[i + 1]
                            drawLine(a.screenX, a.screenY, b.screenX, b.screenY, pen: op.pen)
                        }
                    }
                case .floodFill:
                    for seed in op.points {
                        floodFill(seedX: seed.screenX, seedY: seed.screenY, pen: op.pen)
                    }
                }
            }
        }

        if includeBitmaps {
            for bm in document.bitmaps {
                let baseX = Int(bm.x) + KickstartBootScreenLayout.originX
                let baseY = Int(bm.y) + KickstartBootScreenLayout.originY
                let wWords = Int(bm.widthWords)
                for row in 0..<Int(bm.height) {
                    for col in 0..<wWords {
                        let idx = row * wWords + col
                        guard idx < bm.words.count else { continue }
                        let word = bm.words[idx]
                        for bit in 0..<16 {
                            if (word & (0x8000 >> bit)) != 0 {
                                setPixel(baseX + col * 16 + bit, baseY + row, pen: bm.pen)
                            }
                        }
                    }
                }
            }
        }

        return pixels
    }

    static func renderCGImage(
        _ document: KickstartBootScreenDocument,
        includeVectors: Bool = true,
        includeBitmaps: Bool = true
    ) -> CGImage? {
        let width = KickstartBootScreenLayout.screenWidth
        let height = KickstartBootScreenLayout.screenHeight
        let indexed = renderIndexedPixels(document, includeVectors: includeVectors, includeBitmaps: includeBitmaps)

        let palRGB: [(UInt8, UInt8, UInt8)] = (0..<4).map { i in
            i < document.palette.count ? document.palette[i].rgb8 : (0, 0, 0)
        }

        var rgba = Data(count: width * height * 4)
        rgba.withUnsafeMutableBytes { raw in
            guard let dst = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<indexed.count {
                let color = palRGB[Int(indexed[i] & 0x03)]
                let o = i * 4
                dst[o] = color.0
                dst[o + 1] = color.1
                dst[o + 2] = color.2
                dst[o + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: rgba as CFData) else { return nil }

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    // MARK: SVG Export & Import

    static func exportSVG(_ document: KickstartBootScreenDocument) -> String {
        let pal = (0..<4).map { i in
            i < document.palette.count ? document.palette[i].cssHex : "#000000"
        }
        var lines: [String] = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<svg xmlns="http://www.w3.org/2000/svg" width="320" height="200" viewBox="0 0 320 200">"#,
            #"  <rect width="320" height="200" fill="\#(pal[0])"/>"#,
            #"  <g transform="translate(\#(KickstartBootScreenLayout.originX),\#(KickstartBootScreenLayout.originY))" style="image-rendering:pixelated">"#
        ]

        for op in document.vectorOps where !op.points.isEmpty {
            let color = pal[Int(op.pen & 0x03)]
            switch op.kind {
            case .polyline:
                if op.points.count == 1 {
                    let p = op.points[0]
                    lines.append(#"    <line x1="\#(p.x)" y1="\#(p.y)" x2="\#(p.x)" y2="\#(p.y)" stroke="\#(color)" stroke-width="1" fill="none"/>"#)
                } else if op.points.count == 2 {
                    let a = op.points[0], b = op.points[1]
                    lines.append(#"    <line x1="\#(a.x)" y1="\#(a.y)" x2="\#(b.x)" y2="\#(b.y)" stroke="\#(color)" stroke-width="1" fill="none"/>"#)
                } else if op.points.first == op.points.last {
                    let pts = op.points.dropLast().map { "\($0.x),\($0.y)" }.joined(separator: " ")
                    lines.append(#"    <polygon points="\#(pts)" stroke="\#(color)" stroke-width="1" fill="none"/>"#)
                } else {
                    let pts = op.points.map { "\($0.x),\($0.y)" }.joined(separator: " ")
                    lines.append(#"    <polyline points="\#(pts)" stroke="\#(color)" stroke-width="1" fill="none"/>"#)
                }
            case .floodFill:
                for p in op.points {
                    lines.append(#"    <circle cx="\#(p.x)" cy="\#(p.y)" r="1.5" fill="\#(color)" stroke="none" data-amiga-op="flood"/>"#)
                }
            }
        }

        lines.append("  </g>")
        lines.append("</svg>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func importSVG(_ svgData: Data, into existing: KickstartBootScreenDocument) throws -> KickstartBootScreenDocument {
        let delegate = BootScreenSVGParserDelegate()
        let parser = XMLParser(data: svgData)
        parser.delegate = delegate
        guard parser.parse() else {
            throw KickstartBootScreenError.invalidSVG(parser.parserError?.localizedDescription ?? "Malformed XML.")
        }
        if let parseError = delegate.failure {
            throw parseError
        }

        var palette = existing.palette.count == 4
            ? existing.palette
            : [0x0113, 0x0000, 0x0EEF, 0x038F].map(AmigaColor12.init(word16:))

        var assignedColors: [AmigaColor12: UInt8] = [:]
        var nextSlot = 0

        if let bgColor = delegate.backgroundColor {
            palette[0] = bgColor
            assignedColors[bgColor] = 0
            nextSlot = 1
        }

        func resolvePen(for color: AmigaColor12?) throws -> UInt8 {
            guard let color else { return 1 }
            if let existingPen = assignedColors[color] {
                return existingPen
            }
            if nextSlot == 0 {
                // No background rect specified: match existing pen 0 if identical, else start at pen 0
                if let matchIdx = palette.firstIndex(of: color), !assignedColors.values.contains(UInt8(matchIdx)) {
                    assignedColors[color] = UInt8(matchIdx)
                    return UInt8(matchIdx)
                }
                nextSlot = 1
            }
            if let matchIdx = palette.firstIndex(of: color), !assignedColors.values.contains(UInt8(matchIdx)) {
                assignedColors[color] = UInt8(matchIdx)
                return UInt8(matchIdx)
            }
            while nextSlot < 4, assignedColors.values.contains(UInt8(nextSlot)) {
                nextSlot += 1
            }
            guard nextSlot < 4 else {
                throw KickstartBootScreenError.tooManyColors(actual: assignedColors.count + 1, max: 4)
            }
            let pen = UInt8(nextSlot)
            palette[nextSlot] = color
            assignedColors[color] = pen
            nextSlot += 1
            return pen
        }

        var newOps: [BootScreenVectorOp] = []
        for elem in delegate.elements {
            let pen = try resolvePen(for: elem.color)
            if elem.kind == .floodFill, let last = newOps.last, last.kind == .floodFill, last.pen == pen {
                newOps[newOps.count - 1].points.append(contentsOf: elem.points)
            } else {
                newOps.append(BootScreenVectorOp(kind: elem.kind, pen: pen, points: elem.points))
            }
        }

        // Validate vector byte limit up front
        _ = try encodeVectors(newOps)

        var updated = existing
        updated.palette = palette
        updated.vectorOps = newOps
        return updated
    }

    // MARK: Helper

    private static func readUInt16BE(_ data: Data, at offset: Int) -> UInt16 {
        (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }
}

// MARK: - Pure-Swift SVG Parser Delegate

private final class BootScreenSVGParserDelegate: NSObject, XMLParserDelegate {
    struct ParsedElement {
        let kind: BootScreenVectorOpKind
        let color: AmigaColor12?
        let points: [BootPoint]
    }

    var backgroundColor: AmigaColor12?
    var elements: [ParsedElement] = []
    var failure: KickstartBootScreenError?

    private var transformStack: [(Double, Double)] = [(0, 0)]

    private var currentOffset: (Double, Double) {
        transformStack.last ?? (0, 0)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        let styleMap = parseStyle(attributeDict["style"])
        let txDelta = parseTranslate(attributeDict["transform"])
        let parent = currentOffset
        let nextOffset = (parent.0 + txDelta.0, parent.1 + txDelta.1)
        transformStack.append(nextOffset)

        let stroke = AmigaColor12.fromCSSHex(styleMap["stroke"] ?? attributeDict["stroke"] ?? "")
        let fill = AmigaColor12.fromCSSHex(styleMap["fill"] ?? attributeDict["fill"] ?? "")

        func toBootPoint(_ x: Double, _ y: Double) -> BootPoint {
            let screenX = Int((x + nextOffset.0).rounded())
            let screenY = Int((y + nextOffset.1).rounded())
            return BootPoint(
                clampingX: screenX - KickstartBootScreenLayout.originX,
                y: screenY - KickstartBootScreenLayout.originY
            )
        }

        switch name {
        case "rect":
            let x = parseDouble(attributeDict["x"]) ?? 0
            let y = parseDouble(attributeDict["y"]) ?? 0
            let w = parseDouble(attributeDict["width"]) ?? 0
            let h = parseDouble(attributeDict["height"]) ?? 0
            if w >= Double(KickstartBootScreenLayout.screenWidth) - 1,
               h >= Double(KickstartBootScreenLayout.screenHeight) - 1,
               let fill {
                backgroundColor = fill
            } else if w > 0 || h > 0 {
                let p0 = toBootPoint(x, y)
                let p1 = toBootPoint(x + w, y)
                let p2 = toBootPoint(x + w, y + h)
                let p3 = toBootPoint(x, y + h)
                elements.append(ParsedElement(kind: .polyline, color: stroke ?? fill, points: [p0, p1, p2, p3, p0]))
            }

        case "line":
            guard let x1 = parseDouble(attributeDict["x1"]),
                  let y1 = parseDouble(attributeDict["y1"]),
                  let x2 = parseDouble(attributeDict["x2"]),
                  let y2 = parseDouble(attributeDict["y2"]) else { return }
            elements.append(ParsedElement(kind: .polyline, color: stroke ?? fill, points: [toBootPoint(x1, y1), toBootPoint(x2, y2)]))

        case "polyline":
            let pts = parsePointList(attributeDict["points"]).map { toBootPoint($0.0, $0.1) }
            if !pts.isEmpty {
                elements.append(ParsedElement(kind: .polyline, color: stroke ?? fill, points: pts))
            }

        case "polygon":
            var pts = parsePointList(attributeDict["points"]).map { toBootPoint($0.0, $0.1) }
            if pts.count >= 2, pts.first != pts.last {
                pts.append(pts[0])
            }
            if !pts.isEmpty {
                elements.append(ParsedElement(kind: .polyline, color: stroke ?? fill, points: pts))
            }

        case "circle":
            guard let cx = parseDouble(attributeDict["cx"]),
                  let cy = parseDouble(attributeDict["cy"]) else { return }
            elements.append(ParsedElement(kind: .floodFill, color: fill ?? stroke, points: [toBootPoint(cx, cy)]))

        case "path":
            guard let d = attributeDict["d"], !d.isEmpty else { return }
            let subpaths = parseSVGPath(d)
            for sub in subpaths where !sub.isEmpty {
                elements.append(ParsedElement(kind: .polyline, color: stroke ?? fill, points: sub.map { toBootPoint($0.0, $0.1) }))
            }

        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if transformStack.count > 1 {
            transformStack.removeLast()
        }
    }

    private func parseStyle(_ raw: String?) -> [String: String] {
        guard let raw else { return [:] }
        var map: [String: String] = [:]
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                map[parts[0].trimmingCharacters(in: .whitespaces).lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return map
    }

    private func parseTranslate(_ raw: String?) -> (Double, Double) {
        guard let raw, let range = raw.range(of: "translate(") else { return (0, 0) }
        let after = raw[range.upperBound...]
        guard let endIdx = after.firstIndex(of: ")") else { return (0, 0) }
        let body = after[..<endIdx]
        let nums = body
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap { Double($0) }
        guard !nums.isEmpty else { return (0, 0) }
        return (nums[0], nums.count > 1 ? nums[1] : 0)
    }

    private func parseDouble(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        return Double(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func parsePointList(_ raw: String?) -> [(Double, Double)] {
        guard let raw else { return [] }
        let tokens = raw
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap { Double($0) }
        var pts: [(Double, Double)] = []
        pts.reserveCapacity(tokens.count / 2)
        var i = 0
        while i + 1 < tokens.count {
            pts.append((tokens[i], tokens[i + 1]))
            i += 2
        }
        return pts
    }

    private func parseSVGPath(_ d: String) -> [[(Double, Double)]] {
        var tokens: [String] = []
        var buffer = ""
        for ch in d {
            if ch.isLetter {
                if !buffer.isEmpty { tokens.append(buffer); buffer = "" }
                tokens.append(String(ch))
            } else if ch == "," || ch.isWhitespace {
                if !buffer.isEmpty { tokens.append(buffer); buffer = "" }
            } else if ch == "-" && !buffer.isEmpty && buffer.last != "e" && buffer.last != "E" {
                tokens.append(buffer)
                buffer = "-"
            } else {
                buffer.append(ch)
            }
        }
        if !buffer.isEmpty { tokens.append(buffer) }

        var subpaths: [[(Double, Double)]] = []
        var current: [(Double, Double)] = []
        var pos = (0.0, 0.0)
        var start = (0.0, 0.0)
        var idx = 0
        var cmd = ""

        func nextNum() -> Double? {
            guard idx < tokens.count, let v = Double(tokens[idx]) else { return nil }
            idx += 1
            return v
        }

        while idx < tokens.count {
            if tokens[idx].count == 1, let first = tokens[idx].first, first.isLetter {
                cmd = tokens[idx]
                idx += 1
            }

            switch cmd {
            case "M", "m":
                guard let x = nextNum(), let y = nextNum() else { break }
                if !current.isEmpty { subpaths.append(current); current = [] }
                pos = cmd == "M" ? (x, y) : (pos.0 + x, pos.1 + y)
                start = pos
                current.append(pos)
                cmd = cmd == "M" ? "L" : "l"
            case "L", "l":
                guard let x = nextNum(), let y = nextNum() else { break }
                pos = cmd == "L" ? (x, y) : (pos.0 + x, pos.1 + y)
                current.append(pos)
            case "H", "h":
                guard let x = nextNum() else { break }
                pos.0 = cmd == "H" ? x : pos.0 + x
                current.append(pos)
            case "V", "v":
                guard let y = nextNum() else { break }
                pos.1 = cmd == "V" ? y : pos.1 + y
                current.append(pos)
            case "Z", "z":
                if let first = current.first, let last = current.last, first.0 != last.0 || first.1 != last.1 {
                    current.append(start)
                }
                pos = start
                if !current.isEmpty { subpaths.append(current); current = [] }
            default:
                idx += 1
            }
        }
        if !current.isEmpty { subpaths.append(current) }
        return subpaths
    }
}
