import Foundation

extension AtlasStructureRecord {
    var side: String { hemisphere.capitalized }

    var layerName: String {
        switch tier {
        case "cortex": "Cerebral hemispheres"
        case "cerebellum": "Cerebellum"
        case "brainstem_shell": "Brainstem shell"
        case "deep_forebrain": "Deep forebrain"
        case "brainstem_nucleus": "Brainstem structures"
        case "ventricles": "Ventricles"
        case "cn_root": "Cranial nerves"
        default: tier.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private var aliases: String {
        if entityName.hasSuffix("Hippocampus") { return "hippocampus" }
        let basalGanglia = ["Caudate", "Putamen", "GlobusPallidusExternal",
                            "GlobusPallidusInternal", "Accumbens", "VentralPallidum"]
        return basalGanglia.contains(where: { entityName.hasSuffix($0) }) ? "basal ganglia" : ""
    }

    func matches(_ query: String) -> Bool {
        let terms = query.lowercased().split { $0.isWhitespace || $0 == "," }
        guard !terms.isEmpty else { return true }
        let index = [displayName, entityName, layerName, tier, side, aliases]
            .joined(separator: " ").lowercased()
        let cranialNerve = terms.contains("cn")
        return terms.allSatisfy { term in
            if term == "left" || term == "right" {
                return hemisphere.lowercased() == term
            }
            // The mixed brainstem_nucleus tier also contains structures such as PAG.
            if term == "nucleus" || term == "nuclei" {
                return displayName.lowercased().contains(#/\b(?:nucleus|nuclei)\b/#)
            }
            // Preserve individual numerals in labels such as "(NTS, CN VII, IX, X)".
            if cranialNerve && term.allSatisfy({ "ivx".contains($0) }) {
                return displayName.lowercased().split(whereSeparator: { !$0.isLetter }).contains(term)
            }
            return index.contains(term == "tracts" ? "tract" : term)
        }
    }
}
