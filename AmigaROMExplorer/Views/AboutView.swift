import SwiftUI

struct AboutView: View {
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Amiga ROM Explorer"
    }

    var body: some View {
        VStack(spacing: 15) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .gray.opacity(0.5), radius: 10, x: 0, y: 5)
                .frame(width: 128, height: 128)

            Text(appName)
                .font(.title2.weight(.semibold))

            Text("Version \(appVersion) (Build \(buildNumber))")
                .font(.callout)
                .foregroundStyle(.secondary)

            Text("Native macOS Amiga Kickstart workbench, firmware atlas, 68k binary inspector, EPROM prep tool, Kickstart 1.3 Boot Screen editor, and custom ROM builder.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)

            Divider()

            Text("FEATURES")
                .font(.caption.weight(.semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("📚 148-profile reference catalog & Hardware Readiness (13 Amiga models)")
                Text("🔎 68k binary inspector, .zip scanning & Finder Quick Look previews")
                Text("🛠️ ROM Workshop: EPROM prep (HI/LO, 27C400, byte-swap) & Cloanto decrypt")
                Text("🎨 Visual Kickstart 1.3 Boot Screen palette & vector editor (SVG round-trip)")
                Text("🧩 IPS/BPS patcher, safe string/hex editing & custom 512 KB / 1 MB builder")
                Text("🚀 Emulator/WHDLoad export & optional local Ollama enrichment")
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            Text("CONTRIBUTIONS & LINKS")
                .font(.caption.weight(.semibold))

            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("👤 Created by [Mario Esposito](https://github.com/GINNOV)")
                    Text("🐛 [Report bugs or suggest features](https://github.com/GINNOV/AmigaROMExplorer/issues)")
                    Text("🌎 More Amiga tools [here](https://ginnov.github.io/littlethings)")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("🧠 Optional [Ollama](https://ollama.com) enrichment")
                    Text("📦 [AmigaROMExplorer on GitHub](https://github.com/GINNOV/AmigaROMExplorer)")
                    Text("📖 [User Guide & 9 Recipes](https://ginnov.github.io/littlethings/amiga/amigaromexplorer_guide.html)")
                    Text("❣️ Built for Amiga preservationists.")
                }
            }
            .font(.caption)
        }
        .padding(30)
        .frame(width: 520)
    }
}