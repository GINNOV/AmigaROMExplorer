import Testing
@testable import AmigaROMExplorer

struct ROMPathParserTests {
    @Test func betaGoodDeveloperIsNotClassifiedAsVerifiedGood() {
        let entry = ManifestEntry(
            source: "Kickstart v3.1 r40.068 (1993-12)(Commodore)(A600)(beta)[!][developer].zip",
            destination: "kickstart/v3-1-r40-068/a600/beta-good-developer/kickstart-v3-1-r40-068-1993-12-commodore-a600-beta-good-developer.rom",
            status: .moved
        )
        let parsed = ROMPathParser.parse(manifest: entry)
        #expect(parsed.dumpQuality == .beta)
    }

    @Test func badDumpWithNoteIsClassifiedAsBadDump() {
        let entry = ManifestEntry(
            source: "Kickstart v2.04 r37.175 (1991-05)(Commodore)(A500+)[b ftp transfer].zip",
            destination: "kickstart/v2-04-r37-175/a500plus/b-ftp-transfer/kickstart-v2-04-r37-175-1991-05-commodore-a500plus-b-ftp-transfer.rom",
            status: .moved
        )
        let parsed = ROMPathParser.parse(manifest: entry)
        #expect(parsed.dumpQuality == .badDump)
    }

    @Test func hardwareTokensAvoidSubstringCollisions() {
        let a500Plus = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Kickstart v2.04 r37.175 (1991-05)(Commodore)(A500+)[!].zip",
            destination: "kickstart/v2-04-r37-175/a500plus/good/kickstart-v2-04-r37-175-1991-05-commodore-a500plus-good.rom",
            status: .moved
        ))
        #expect(a500Plus.hardwareTokens == ["a500plus"])

        let a600HD = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Kickstart v2.05 r37.300 (1991-11)(Commodore)(A600HD)[!].zip",
            destination: "kickstart/v2-05-r37-300/a600hd/good/kickstart-v2-05-r37-300-1991-11-commodore-a600hd-good.rom",
            status: .moved
        ))
        #expect(a600HD.hardwareTokens == ["a600hd"])

        let a4000T = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Kickstart v3.1 r40.070 (1994-02)(Commodore)(A4000T)[!].zip",
            destination: "kickstart/v3-1-r40-070/a4000t/good/kickstart-v3-1-r40-070-1994-02-commodore-a4000t-good.rom",
            status: .moved
        ))
        #expect(a4000T.hardwareTokens == ["a4000t"])
    }

    @Test func parsesExtendedROMPathComponents() {
        let parsed = ROMPathParser.parse(manifest: ManifestEntry(
            source: "CD32 Extended-ROM r40.60 (1993)(Commodore)(CD32).zip",
            destination: "extended-rom/cd32/r40-60/standard/cd32-extended-rom-r40-60-1993-commodore-cd32.rom",
            status: .moved
        ))
        #expect(parsed.machinePath == "cd32")
        #expect(parsed.versionLabel == "r40.60")
        #expect(parsed.variantLabel == "standard")
    }

    @Test func parsesCartridgeUnknownVersionPathComponents() {
        let parsed = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Action Replay 1200 (199x)(Datel Electronics).zip",
            destination: "cartridges/action-replay/a1200/unknown-version/standard/action-replay-1200-199x-datel-electronics.rom",
            status: .moved
        ))
        #expect(parsed.machinePath == "a1200")
        #expect(parsed.versionLabel.isEmpty)
        #expect(parsed.variantLabel == "standard")
        #expect(parsed.publisher == "Datel Electronics")
    }

    @Test func extractsPublisherForYearMonthDates() {
        let parsed = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Kickstart v3.1 r40.063 (1993-07)(Acme Hardware)(A500)[!].zip",
            destination: "kickstart/v3-1-r40-063/a500/good/kickstart.rom",
            status: .moved
        ))
        #expect(parsed.publisher == "Acme Hardware")
        #expect(parsed.year == 1993)
    }

    @Test func doesNotParseA2000AsYear2000() {
        let parsed = ROMPathParser.parse(manifest: ManifestEntry(
            source: "Kickstart v2.04 (A2000).zip",
            destination: "kickstart/v2-04/a2000/standard/kickstart-a2000.rom",
            status: .moved
        ))
        #expect(parsed.year == nil)
    }
}
