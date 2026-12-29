import Foundation

enum ROMLayoutPreset: String, CaseIterable, Identifiable, Sendable {
    case kickstart256KB
    case kickstart512KB
    case extended1MB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kickstart256KB: "256 KB ($FC0000)"
        case .kickstart512KB: "512 KB ($F80000)"
        case .extended1MB: "1 MB Extended ($E00000 + $F80000)"
        }
    }

    var totalBytes: Int {
        switch self {
        case .kickstart256KB: 262_144
        case .kickstart512KB: 524_288
        case .extended1MB: 1_048_576
        }
    }

    var baseAddress: UInt32 {
        switch self {
        case .kickstart256KB: 0x00FC_0000
        case .kickstart512KB: 0x00F8_0000
        case .extended1MB: 0x00E0_0000
        }
    }

    var magic: UInt16 {
        switch self {
        case .kickstart256KB: 0x1111
        case .kickstart512KB: 0x1114
        case .extended1MB: 0x1116
        }
    }
}

struct BuilderModuleInput: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let fileURL: URL?
    let hunkData: Data
    let detectedInfo: String

    init(id: UUID = UUID(), name: String, fileURL: URL? = nil, hunkData: Data, detectedInfo: String = "AmigaDOS Hunk") {
        self.id = id
        self.name = name
        self.fileURL = fileURL
        self.hunkData = hunkData
        self.detectedInfo = detectedInfo
    }
}

struct BuilderValidationIssue: Identifiable, Hashable, Sendable {
    enum Severity: String, Sendable {
        case error
        case warning
    }

    let id = UUID()
    let severity: Severity
    let message: String
}

struct ROMBuildOutput: Sendable {
    let romData: Data
    let extendedHalfData: Data?
    let standardHalfData: Data?
    let inspection: ROMBinaryInspection
    let usedBytes: Int
    let capacityBytes: Int
    let injectedModules: [ROMResidentModule]
    let warnings: [BuilderValidationIssue]
}

enum ROMBuilderError: LocalizedError {
    case capacityExceeded(needed: Int, available: Int)
    case invalidBaseROM(String)
    case invalidModuleBounds

    var errorDescription: String? {
        switch self {
        case .capacityExceeded(let needed, let available):
            "Not enough free space in ROM: added modules require \(needed) bytes, but only \(available) bytes are available. Try switching to 1 MB Extended layout."
        case .invalidBaseROM(let msg): msg
        case .invalidModuleBounds: "Resident module bounds exceed ROM image size."
        }
    }
}

enum ROMBuilderEngine {
    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { raw in
            let b0 = UInt32(raw[offset]) << 24
            let b1 = UInt32(raw[offset + 1]) << 16
            let b2 = UInt32(raw[offset + 2]) << 8
            let b3 = UInt32(raw[offset + 3])
            return b0 | b1 | b2 | b3
        }
    }

    static func extractResident(module: ROMResidentModule, from romData: Data) throws -> Data {
        guard module.offset >= 0, module.offset + 26 <= romData.count else {
            throw ROMBuilderError.invalidModuleBounds
        }
        let endSkip = readUInt32BE(romData, at: module.offset + 6)
        guard endSkip > module.address else {
            throw ROMBuilderError.invalidModuleBounds
        }
        let length = Int(endSkip - module.address)
        let endOffset = module.offset + length
        guard endOffset <= romData.count else {
            throw ROMBuilderError.invalidModuleBounds
        }
        return romData.subdata(in: module.offset..<endOffset)
    }

    static func trailingFreeSpace(in romData: Data) -> (offset: Int, freeBytes: Int) {
        guard romData.count > 0x40 else { return (romData.count, 0) }
        let footerStart = romData.count - 0x18
        var cursor = footerStart
        romData.withUnsafeBytes { raw in
            while cursor > 0x100 {
                let b = raw[cursor - 1]
                if b == 0xFF || b == 0x00 {
                    cursor -= 1
                } else {
                    break
                }
            }
        }
        let aligned = (cursor + 3) & ~3
        if aligned >= footerStart {
            return (footerStart, 0)
        }
        return (aligned, footerStart - aligned)
    }

    static func validate(
        baseROM: Data?,
        layout: ROMLayoutPreset,
        removedResidentOffsets: Set<Int>,
        addedModules: [BuilderModuleInput]
    ) -> [BuilderValidationIssue] {
        var issues: [BuilderValidationIssue] = []

        if let baseROM {
            let inspection = ROMBinaryInspector.inspect(data: baseROM)
            let remaining = inspection.residents.filter { !removedResidentOffsets.contains($0.offset) }
            let hasExec = remaining.contains { $0.name.lowercased() == "exec.library" }
            if !remaining.isEmpty && !hasExec {
                issues.append(BuilderValidationIssue(severity: .warning, message: "exec.library is missing or stripped — this ROM will not boot standard AmigaOS."))
            }

            if layout != .extended1MB {
                let (_, freeBytes) = trailingFreeSpace(in: baseROM)
                let addedEstimate = addedModules.reduce(0) { $0 + $1.hunkData.count }
                if addedEstimate > freeBytes {
                    issues.append(BuilderValidationIssue(
                        severity: .error,
                        message: "Added modules (~\(addedEstimate / 1024) KB) exceed trailing free space (\(freeBytes / 1024) KB). Consider 1 MB Extended layout."
                    ))
                }
            }
        } else if !addedModules.isEmpty {
            let estimate = addedModules.reduce(0) { $0 + $1.hunkData.count }
            let usable = layout == .extended1MB ? 524_288 - 0x118 : layout.totalBytes - 0x118
            if estimate > usable {
                issues.append(BuilderValidationIssue(severity: .error, message: "Added modules exceed layout capacity."))
            }
        }

        let names = addedModules.map { $0.name.lowercased() }
        if Set(names).count != names.count {
            issues.append(BuilderValidationIssue(severity: .warning, message: "Duplicate module filenames detected in the build queue."))
        }

        return issues
    }

    static func build(
        baseROM: Data?,
        layout: ROMLayoutPreset,
        removedResidentOffsets: Set<Int> = [],
        addedModules: [BuilderModuleInput] = [],
        romVersion: UInt16 = 40,
        romRevision: UInt16 = 68
    ) throws -> ROMBuildOutput {
        let warnings = validate(
            baseROM: baseROM,
            layout: layout,
            removedResidentOffsets: removedResidentOffsets,
            addedModules: addedModules
        )

        switch layout {
        case .extended1MB:
            return try buildExtended1MB(
                baseROM: baseROM,
                removedResidentOffsets: removedResidentOffsets,
                addedModules: addedModules,
                romVersion: romVersion,
                romRevision: romRevision,
                warnings: warnings
            )
        case .kickstart256KB, .kickstart512KB:
            return try buildSingleImage(
                baseROM: baseROM,
                layout: layout,
                removedResidentOffsets: removedResidentOffsets,
                addedModules: addedModules,
                romVersion: romVersion,
                romRevision: romRevision,
                warnings: warnings
            )
        }
    }

    private static func buildSingleImage(
        baseROM: Data?,
        layout: ROMLayoutPreset,
        removedResidentOffsets: Set<Int>,
        addedModules: [BuilderModuleInput],
        romVersion: UInt16,
        romRevision: UInt16,
        warnings: [BuilderValidationIssue]
    ) throws -> ROMBuildOutput {
        var buffer: Data
        var cursor: Int
        let footerStart: Int

        if let baseROM {
            guard baseROM.count == layout.totalBytes else {
                throw ROMBuilderError.invalidBaseROM("Base ROM size (\(baseROM.count) B) does not match \(layout.title) (\(layout.totalBytes) B).")
            }
            buffer = baseROM
            if !removedResidentOffsets.isEmpty {
                let inspection = ROMBinaryInspector.inspect(data: buffer)
                for mod in inspection.residents where removedResidentOffsets.contains(mod.offset) {
                    let endSkip = readUInt32BE(buffer, at: mod.offset + 6)
                    let endOffset = min(buffer.count - 0x18, mod.offset + Int(endSkip &- mod.address))
                    if endOffset > mod.offset {
                        for idx in mod.offset..<endOffset {
                            buffer[idx] = 0xFF
                        }
                    }
                }
            }
            let slack = trailingFreeSpace(in: buffer)
            cursor = slack.offset
            footerStart = buffer.count - 0x18
        } else {
            buffer = Data(repeating: 0xFF, count: layout.totalBytes)
            writeKickstartHeader(into: &buffer, magic: layout.magic, baseAddress: layout.baseAddress, romVersion: romVersion, romRevision: romRevision)
            cursor = 0x100
            footerStart = buffer.count - 0x18
        }

        var injected: [ROMResidentModule] = []
        for module in addedModules {
            let targetAddr = layout.baseAddress &+ UInt32(cursor)
            let relocated = try AmigaHunkRelocator.relocate(hunkData: module.hunkData, toBaseAddress: targetAddr)
            let alignedLen = (relocated.data.count + 3) & ~3
            guard cursor + alignedLen <= footerStart else {
                throw ROMBuilderError.capacityExceeded(needed: alignedLen, available: max(0, footerStart - cursor))
            }
            buffer.replaceSubrange(cursor..<(cursor + relocated.data.count), with: relocated.data)
            injected.append(contentsOf: relocated.residents.map {
                ROMResidentModule(
                    offset: cursor + $0.offset,
                    address: $0.address,
                    flags: $0.flags,
                    version: $0.version,
                    type: $0.type,
                    priority: $0.priority,
                    name: $0.name,
                    idString: $0.idString
                )
            })
            cursor += alignedLen
        }

        let finalized = try ROMWorkshopEngine.repairAmigaChecksum(buffer)
        let inspection = ROMBinaryInspector.inspect(data: finalized, fileName: "custom-\(layout.rawValue).rom")
        return ROMBuildOutput(
            romData: finalized,
            extendedHalfData: nil,
            standardHalfData: nil,
            inspection: inspection,
            usedBytes: cursor,
            capacityBytes: footerStart,
            injectedModules: injected,
            warnings: warnings
        )
    }

    private static func buildExtended1MB(
        baseROM: Data?,
        removedResidentOffsets: Set<Int>,
        addedModules: [BuilderModuleInput],
        romVersion: UInt16,
        romRevision: UInt16,
        warnings: [BuilderValidationIssue]
    ) throws -> ROMBuildOutput {
        let halfSize = 524_288
        let extBase: UInt32 = 0x00E0_0000
        let stdBase: UInt32 = 0x00F8_0000

        // Lower 512 KB ($E00000 Extended ROM)
        var extHalf = Data(repeating: 0xFF, count: halfSize)
        writeKickstartHeader(into: &extHalf, magic: 0x1116, baseAddress: extBase, romVersion: romVersion, romRevision: romRevision)
        var cursor = 0x100
        let footerStart = halfSize - 0x18

        var injected: [ROMResidentModule] = []
        for module in addedModules {
            let targetAddr = extBase &+ UInt32(cursor)
            let relocated = try AmigaHunkRelocator.relocate(hunkData: module.hunkData, toBaseAddress: targetAddr)
            let alignedLen = (relocated.data.count + 3) & ~3
            guard cursor + alignedLen <= footerStart else {
                throw ROMBuilderError.capacityExceeded(needed: alignedLen, available: max(0, footerStart - cursor))
            }
            extHalf.replaceSubrange(cursor..<(cursor + relocated.data.count), with: relocated.data)
            injected.append(contentsOf: relocated.residents.map {
                ROMResidentModule(
                    offset: cursor + $0.offset,
                    address: $0.address,
                    flags: $0.flags,
                    version: $0.version,
                    type: $0.type,
                    priority: $0.priority,
                    name: $0.name,
                    idString: $0.idString
                )
            })
            cursor += alignedLen
        }
        let extFinal = try ROMWorkshopEngine.repairAmigaChecksum(extHalf)

        // Upper 512 KB ($F80000 Standard Kickstart ROM)
        var stdHalf: Data
        if let baseROM {
            guard baseROM.count == halfSize else {
                throw ROMBuilderError.invalidBaseROM("1 MB Extended mode expects a 512 KB base Kickstart ROM (got \(baseROM.count) bytes).")
            }
            stdHalf = baseROM
            if !removedResidentOffsets.isEmpty {
                let inspection = ROMBinaryInspector.inspect(data: stdHalf)
                for mod in inspection.residents where removedResidentOffsets.contains(mod.offset) {
                    let endSkip = readUInt32BE(stdHalf, at: mod.offset + 6)
                    let endOffset = min(stdHalf.count - 0x18, mod.offset + Int(endSkip &- mod.address))
                    if endOffset > mod.offset {
                        for idx in mod.offset..<endOffset {
                            stdHalf[idx] = 0xFF
                        }
                    }
                }
            }
        } else {
            stdHalf = Data(repeating: 0xFF, count: halfSize)
            writeKickstartHeader(into: &stdHalf, magic: 0x1114, baseAddress: stdBase, romVersion: romVersion, romRevision: romRevision)
        }
        let stdFinal = try ROMWorkshopEngine.repairAmigaChecksum(stdHalf)

        var combined = Data(capacity: 1_048_576)
        combined.append(extFinal)
        combined.append(stdFinal)

        let inspection = ROMBinaryInspector.inspect(data: combined, fileName: "custom-1mb-kickstart.rom")
        return ROMBuildOutput(
            romData: combined,
            extendedHalfData: extFinal,
            standardHalfData: stdFinal,
            inspection: inspection,
            usedBytes: cursor,
            capacityBytes: footerStart,
            injectedModules: injected,
            warnings: warnings
        )
    }

    private static func writeKickstartHeader(
        into buffer: inout Data,
        magic: UInt16,
        baseAddress: UInt32,
        romVersion: UInt16,
        romRevision: UInt16
    ) {
        buffer[0] = UInt8((magic >> 8) & 0xFF)
        buffer[1] = UInt8(magic & 0xFF)
        buffer[2] = 0x4E; buffer[3] = 0xF9 // JMP
        let pc = baseAddress &+ 0x00D2
        buffer[4] = UInt8((pc >> 24) & 0xFF)
        buffer[5] = UInt8((pc >> 16) & 0xFF)
        buffer[6] = UInt8((pc >> 8) & 0xFF)
        buffer[7] = UInt8(pc & 0xFF)
        buffer[12] = UInt8((romVersion >> 8) & 0xFF)
        buffer[13] = UInt8(romVersion & 0xFF)
        buffer[14] = UInt8((romRevision >> 8) & 0xFF)
        buffer[15] = UInt8(romRevision & 0xFF)
        buffer[16] = UInt8((romVersion >> 8) & 0xFF)
        buffer[17] = UInt8(romVersion & 0xFF)
        buffer[18] = UInt8((romRevision >> 8) & 0xFF)
        buffer[19] = UInt8(romRevision & 0xFF)
    }
}
