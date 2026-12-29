import SwiftUI

struct ROMQuickLookView: View {
    let inspection: ROMBinaryInspection

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(inspection.fileName)
                        .font(.title2.weight(.bold))
                        .lineLimit(2)
                    Text(inspection.detectedSummary)
                        .font(.subheadline)
                        .foregroundStyle(Color(red: 0.20, green: 0.85, blue: 0.95))
                }
                Spacer()
                if let checksum = inspection.checksum {
                    Label(checksum.isValid ? "Valid" : "Invalid", systemImage: checksum.isValid ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background((checksum.isValid ? Color.green : Color.red).opacity(0.22), in: Capsule())
                        .foregroundStyle(checksum.isValid ? .green : .red)
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Encoding").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(inspection.encoding.label).font(.caption)
                }
                GridRow {
                    Text("Size").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(inspection.byteCount), countStyle: .file) + " (\(inspection.byteCount) bytes)")
                        .font(.caption)
                }
                if let header = inspection.header {
                    GridRow {
                        Text("Kickstart").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(header.versionString) · \(header.romSizeLabel) · Exec v\(header.execVersion).\(header.execRevision)")
                            .font(.caption)
                    }
                }
                GridRow {
                    Text("MD5").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(inspection.md5).font(.caption.monospaced()).textSelection(.enabled)
                }
                GridRow {
                    Text("SHA-1").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(inspection.sha1).font(.caption.monospaced()).textSelection(.enabled)
                }
                GridRow {
                    Text("CRC32").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(inspection.crc32).font(.caption.monospaced()).textSelection(.enabled)
                }
            }

            if !inspection.residents.isEmpty {
                Divider()
                Text("Resident Modules (\(inspection.residents.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.21))

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(inspection.residents.prefix(40)) { mod in
                            HStack(spacing: 10) {
                                Text(mod.addressHex)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .leading)
                                Text(mod.name)
                                    .font(.caption.weight(.medium).monospaced())
                                Text("v\(mod.version)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(Color(red: 0.20, green: 0.85, blue: 0.95))
                                Spacer()
                                Text(mod.type.label)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(minWidth: 520, minHeight: 360, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.04, blue: 0.16),
                    Color(red: 0.04, green: 0.10, blue: 0.22)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .preferredColorScheme(.dark)
    }
}
