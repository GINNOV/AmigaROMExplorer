import Foundation
import Testing
@testable import AmigaROMExplorer

struct AmigaROMMCPServerTests {
    private func parseJSON(_ string: String) throws -> [String: Any] {
        let data = try #require(string.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-mcp-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticKS13ROM() throws -> Data {
        var rom = Data(count: KickstartBootScreenLayout.singleROMSize)
        rom[0] = 0x11; rom[1] = 0x11
        rom[12] = 0x00; rom[13] = 34
        rom[14] = 0x00; rom[15] = 5
        let pal: [UInt16] = [0x0113, 0x0000, 0x0EEF, 0x038F]
        for (i, word) in pal.enumerated() {
            let offset = KickstartBootScreenLayout.paletteOffset + i * 2
            rom[offset] = UInt8((word >> 8) & 0xFF)
            rom[offset + 1] = UInt8(word & 0xFF)
        }
        rom[KickstartBootScreenLayout.vectorOffset] = 0xFF
        rom[KickstartBootScreenLayout.vectorOffset + 1] = 0xFF
        rom[KickstartBootScreenLayout.bitmapOffset] = 0xFF
        rom[KickstartBootScreenLayout.bitmapOffset + 1] = 0xFF
        return try ROMWorkshopEngine.repairAmigaChecksum(rom)
    }

    private func makeToolResultJSON(_ responseString: String) throws -> [String: Any] {
        let response = try parseJSON(responseString)
        let result = try #require(response["result"] as? [String: Any])
        #expect((result["isError"] as? Bool) == false)
        let content = try #require(result["content"] as? [[String: Any]])
        let text = try #require(content.first?["text"] as? String)
        return try parseJSON(text)
    }

    @Test func handlesInitializePingAndListsAllNineTools() throws {
        let server = AmigaROMMCPServer(
            manifestLoader: { [] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [:]) }
        )

        let initResp = try #require(server.handleRequestLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#))
        let initObj = try parseJSON(initResp)
        let initResult = try #require(initObj["result"] as? [String: Any])
        #expect((initResult["protocolVersion"] as? String) == "2024-11-05")

        #expect(server.handleRequestLine(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

        let pingResp = try #require(server.handleRequestLine(#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#))
        let pingObj = try parseJSON(pingResp)
        #expect(pingObj["result"] as? [String: Any] != nil)

        let listResp = try #require(server.handleRequestLine(#"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}"#))
        let listObj = try parseJSON(listResp)
        let listResult = try #require(listObj["result"] as? [String: Any])
        let tools = try #require(listResult["tools"] as? [[String: Any]])
        let names = Set(tools.compactMap { $0["name"] as? String })
        #expect(names == Set(AmigaROMMCPServer.toolSummaries.map(\.name)))
        #expect(names.count == 9)
    }

    @Test func searchesCatalogAndInspectsSyntheticROM() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let rom = try makeSyntheticKS13ROM()
        let romURL = dir.appendingPathComponent("kick13.rom")
        try rom.write(to: romURL)
        let md5 = ROMBinaryInspector.md5Hex(rom)

        let destination = "kickstart/v1-3-r34-005/a500/good/kick13.rom"
        let entry = ManifestEntry(source: "Kickstart v1.3 r34.005 (1987)(Commodore)(A500)[!].zip", destination: destination, status: .moved)
        let server = AmigaROMMCPServer(
            manifestLoader: { [entry] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [destination: md5]) },
            researchCacheDirectory: dir.appendingPathComponent("cache")
        )

        let searchReq = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"search_catalog","arguments":{"query":"1.3","category":"kickstart"}}}"#
        let searchData = try makeToolResultJSON(#require(server.handleRequestLine(searchReq)))
        #expect((searchData["returned"] as? Int) == 1)

        let inspectReq = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"inspect_rom","arguments":{"path":"\#(romURL.path)"}}}"#
        let inspectData = try makeToolResultJSON(#require(server.handleRequestLine(inspectReq)))
        #expect((inspectData["md5"] as? String) == md5)
        let header = try #require(inspectData["header"] as? [String: Any])
        #expect((header["version"] as? String) == "v34.5")
        let checksum = try #require(inspectData["checksum"] as? [String: Any])
        #expect((checksum["is_valid"] as? Bool) == true)
        let match = try #require(inspectData["catalog_match"] as? [String: Any])
        #expect((match["destination"] as? String) == destination)
    }

    @Test func savesResearchProfileToCustomCacheDirectory() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cacheDir = dir.appendingPathComponent("Research", isDirectory: true)

        let server = AmigaROMMCPServer(
            manifestLoader: { [] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [:]) },
            researchCacheDirectory: cacheDir
        )

        let reqObj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": [
                "name": "save_research_profile",
                "arguments": [
                    "rom_id": "kickstart/v1-3/a500/test.rom",
                    "summary": "Classic Amiga 500 Kickstart 1.3 profile",
                    "hardware_ids": ["a500", "a2000"]
                ]
            ]
        ]
        let reqLine = String(data: try JSONSerialization.data(withJSONObject: reqObj), encoding: .utf8)!
        let data = try makeToolResultJSON(#require(server.handleRequestLine(reqLine)))
        let savedPath = try #require(data["cache_path"] as? String)
        let savedJSON = try Data(contentsOf: URL(fileURLWithPath: savedPath))
        let decoded = try JSONDecoder().decode(ROMResearch.self, from: savedJSON)
        #expect(decoded.romID == "kickstart/v1-3/a500/test.rom")
        #expect(decoded.summary == "Classic Amiga 500 Kickstart 1.3 profile")
        #expect(decoded.researchSource == .hybrid)
    }

    @Test func recolorsKickstart13BootScreenAndCreatesIPSPatch() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let origURL = dir.appendingPathComponent("kick13.rom")
        let modURL = dir.appendingPathComponent("kick13-amber.rom")
        let ipsURL = dir.appendingPathComponent("amber.ips")
        let origData = try makeSyntheticKS13ROM()
        try origData.write(to: origURL)

        let server = AmigaROMMCPServer(
            manifestLoader: { [] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [:]) },
            researchCacheDirectory: dir.appendingPathComponent("cache")
        )

        let recolorObj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": [
                "name": "kickstart13_boot_screen",
                "arguments": [
                    "rom_path": origURL.path,
                    "action": "recolor",
                    "preset": "amber",
                    "output_path": modURL.path
                ]
            ]
        ]
        let recolorLine = String(data: try JSONSerialization.data(withJSONObject: recolorObj), encoding: .utf8)!
        let recolorRes = try makeToolResultJSON(#require(server.handleRequestLine(recolorLine)))
        #expect((recolorRes["checksum_valid"] as? Bool) == true)

        let patchObj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": [
                "name": "patch_rom",
                "arguments": [
                    "mode": "create",
                    "original_path": origURL.path,
                    "modified_path": modURL.path,
                    "output_path": ipsURL.path
                ]
            ]
        ]
        let patchLine = String(data: try JSONSerialization.data(withJSONObject: patchObj), encoding: .utf8)!
        _ = try makeToolResultJSON(#require(server.handleRequestLine(patchLine)))

        let ipsData = try Data(contentsOf: ipsURL)
        let applied = try ROMWorkshopEngine.applyIPS(patch: ipsData, to: origData)
        #expect(applied == (try Data(contentsOf: modURL)))
    }
}
