import Foundation

enum MachineReadinessStatus: String, Sendable {
    case ready
    case partial
    case missing
    case referenceOnly

    var label: String {
        switch self {
        case .ready: "Ready"
        case .partial: "Partial"
        case .missing: "Missing ROMs"
        case .referenceOnly: "Reference"
        }
    }
}

struct MachineRequirementStatus: Identifiable, Sendable {
    let id: String
    let label: String
    let matchedItem: ROMCatalogItem?

    var isSatisfied: Bool { matchedItem?.isOnDisk == true }
}

struct MachineReadinessSummary: Identifiable, Sendable {
    let model: HardwareModel
    let status: MachineReadinessStatus
    let requirements: [MachineRequirementStatus]
    let totalMatchingROMs: Int
    let installedMatchingROMs: Int

    var id: String { model.id }

    var summaryNote: String {
        let satisfied = requirements.filter(\.isSatisfied).count
        if status == .referenceOnly {
            return "Canonical: \(requirements.map(\.label).joined(separator: " + "))"
        }
        if status == .ready {
            let names = requirements.compactMap { $0.matchedItem?.versionLabel }.filter { !$0.isEmpty }
            return names.isEmpty ? "All required ROMs found" : "Ready (\(names.joined(separator: " + ")))"
        }
        return "\(satisfied) of \(requirements.count) required ROMs found"
    }
}

enum MachineReadinessEvaluator {
    private struct RequirementRule {
        let id: String
        let label: String
        let matches: (ROMCatalogItem) -> Bool
    }

    static func isCanonicalRecommended(_ item: ROMCatalogItem) -> Bool {
        let dest = item.manifest.destination.lowercased()
        if item.parsed.dumpQuality != .good {
            // CD32/A570 extended ROMs in TOSEC are often tagged "standard" rather than "good"
            let isCanonicalStandardExtended = item.category == .extendedROM &&
                (dest.contains("cd32-extended-rom-r40-60") || dest.contains("cdtv-extended-rom-v2-30") || dest.contains("cdtv-extended-rom-v1-0"))
            guard isCanonicalStandardExtended else { return false }
        }

        let canonicalMarkers = [
            "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/",
            "kickstart/v1-2-r33-180/a500-a1000-a2000/good/",
            "kickstart/v2-04-r37-175/a500plus/good/",
            "kickstart/v2-05-r37-350/a600hd/good/",
            "kickstart/v2-05-r37-300/a600hd/good/",
            "kickstart/v3-1-r40-063/a500-a600-a2000/good/",
            "kickstart/v3-1-r40-068/a1200/good/",
            "kickstart/v3-1-r40-068/a3000/good/",
            "kickstart/v3-1-r40-068/a4000/good/",
            "kickstart/v3-1-r40-070/a4000t/good/",
            "kickstart/v3-1-r40-060/cd32/good/",
            "kickstart/v3-2-2-r47-111/",
            "bootstrap/a1000/good/",
            "boot-rom/a3000/v1-4-r36-16/good/",
            "extended-rom/cd32/r40-60/standard/",
            "extended-rom/cdtv/v1-0/good/",
            "extended-rom/a570/v2-30/standard/"
        ]

        return canonicalMarkers.contains { dest.contains($0) }
    }

    static func evaluate(items: [ROMCatalogItem], isReferenceOnlyMode: Bool) -> [MachineReadinessSummary] {
        HardwareModel.catalog.map { model in
            let rules = rules(for: model.id)
            let machineItems = items.filter { $0.machines.contains { $0.id == model.id } }
            let installedCount = machineItems.filter(\.isOnDisk).count

            let reqStatuses = rules.map { rule -> MachineRequirementStatus in
                let candidates = items.filter(rule.matches)
                let chosen = candidates.first(where: { $0.isOnDisk && $0.parsed.dumpQuality == .good })
                    ?? candidates.first(where: \.isOnDisk)
                    ?? candidates.first(where: { $0.parsed.dumpQuality == .good })
                    ?? candidates.first
                return MachineRequirementStatus(id: rule.id, label: rule.label, matchedItem: chosen)
            }

            let status: MachineReadinessStatus
            if isReferenceOnlyMode {
                status = .referenceOnly
            } else {
                let satisfied = reqStatuses.filter(\.isSatisfied).count
                if satisfied == reqStatuses.count && !reqStatuses.isEmpty {
                    status = .ready
                } else if satisfied > 0 {
                    status = .partial
                } else {
                    status = .missing
                }
            }

            return MachineReadinessSummary(
                model: model,
                status: status,
                requirements: reqStatuses,
                totalMatchingROMs: machineItems.count,
                installedMatchingROMs: installedCount
            )
        }
    }

    private static func rules(for modelID: String) -> [RequirementRule] {
        switch modelID {
        case "a1000":
            return [
                RequirementRule(id: "a1000-bootstrap", label: "A1000 Bootstrap ROM") {
                    $0.category == .bootstrap && $0.manifest.destination.contains("a1000")
                },
                RequirementRule(id: "a1000-ks13", label: "Kickstart 1.3 (r34.005)") {
                    $0.manifest.destination.contains("v1-3-r34-005")
                }
            ]
        case "a500":
            return [
                RequirementRule(id: "a500-ks13", label: "Kickstart 1.3 (r34.005)") {
                    $0.manifest.destination.contains("v1-3-r34-005")
                }
            ]
        case "a500plus":
            return [
                RequirementRule(id: "a500plus-ks204", label: "Kickstart 2.04 (r37.175)") {
                    $0.manifest.destination.contains("v2-04-r37-175") && $0.manifest.destination.contains("a500plus")
                }
            ]
        case "a600":
            return [
                RequirementRule(id: "a600-ks", label: "Kickstart 2.05 or 3.1 (r40.063)") {
                    $0.manifest.destination.contains("v3-1-r40-063") || $0.manifest.destination.contains("v2-05-")
                }
            ]
        case "a600hd":
            return [
                RequirementRule(id: "a600hd-ks", label: "Kickstart 2.05 (r37.350 / r37.300)") {
                    $0.manifest.destination.contains("v2-05-r37-350") || $0.manifest.destination.contains("v2-05-r37-300")
                }
            ]
        case "a1200":
            return [
                RequirementRule(id: "a1200-ks31", label: "Kickstart 3.1 (r40.068)") {
                    $0.manifest.destination.contains("v3-1-r40-068") && $0.manifest.destination.contains("/a1200/")
                }
            ]
        case "a2000":
            return [
                RequirementRule(id: "a2000-ks", label: "Kickstart 1.3 (r34.005) or 3.1 (r40.063)") {
                    $0.manifest.destination.contains("v1-3-r34-005") || $0.manifest.destination.contains("v3-1-r40-063")
                }
            ]
        case "a3000":
            return [
                RequirementRule(id: "a3000-rom0", label: "Boot ROM0 (v1.4 r36.16)") {
                    $0.category == .bootROM && $0.manifest.destination.lowercased().contains("rom0")
                },
                RequirementRule(id: "a3000-rom1", label: "Boot ROM1 (v1.4 r36.16)") {
                    $0.category == .bootROM && $0.manifest.destination.lowercased().contains("rom1")
                },
                RequirementRule(id: "a3000-ks31", label: "Kickstart 3.1 (r40.068)") {
                    $0.manifest.destination.contains("v3-1-r40-068") && $0.manifest.destination.contains("/a3000/")
                }
            ]
        case "a4000":
            return [
                RequirementRule(id: "a4000-ks31", label: "Kickstart 3.1 (r40.068)") {
                    $0.manifest.destination.contains("v3-1-r40-068") && $0.manifest.destination.contains("/a4000/")
                }
            ]
        case "a4000t":
            return [
                RequirementRule(id: "a4000t-ks31", label: "Kickstart 3.1 (r40.070)") {
                    $0.manifest.destination.contains("v3-1-r40-070") && $0.manifest.destination.contains("/a4000t/")
                }
            ]
        case "cdtv":
            return [
                RequirementRule(id: "cdtv-ks13", label: "Kickstart 1.3 (r34.005)") {
                    $0.manifest.destination.contains("v1-3-r34-005")
                },
                RequirementRule(id: "cdtv-ext", label: "CDTV Extended ROM") {
                    $0.category == .extendedROM && $0.manifest.destination.contains("/cdtv/")
                }
            ]
        case "cd32":
            return [
                RequirementRule(id: "cd32-ks31", label: "Kickstart 3.1 (r40.060)") {
                    $0.manifest.destination.contains("v3-1-r40-060") && $0.manifest.destination.contains("/cd32/")
                },
                RequirementRule(id: "cd32-ext", label: "CD32 Extended ROM (r40.60)") {
                    $0.category == .extendedROM && $0.manifest.destination.contains("/cd32/")
                }
            ]
        case "a570":
            return [
                RequirementRule(id: "a570-ks13", label: "Kickstart 1.3 (r34.005)") {
                    $0.manifest.destination.contains("v1-3-r34-005")
                },
                RequirementRule(id: "a570-ext", label: "A570 Extended ROM (v2.30)") {
                    $0.category == .extendedROM && $0.manifest.destination.contains("/a570/")
                }
            ]
        default:
            return []
        }
    }
}
