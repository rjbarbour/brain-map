/// Offline explanations shared by mirrored records. Source labels describe
/// membership in the atlas and cannot be used as selection IDs.
enum AnatomyContentV1 {
    static let version = 1

    enum Side {
        case left, right
    }

    struct Selection: Equatable {
        let recordID: String
        let entry: Entry
    }

    struct Entry: Equatable {
        let id: String
        let preferredName: String
        let aliases: [String]
        let sourceIDs: [Int]
        let leftRecordID: String?
        let rightRecordID: String?
        let parentID: String?
        let location: String
        let description: String
        let function: String
        let related: [Related]
        let citationKeys: [String]
    }

    struct Related: Equatable {
        let id: String
        let reason: String
        let citationKeys: [String]
    }

    struct Citation: Equatable {
        let key: String
        let bibliography: String
        let identifier: String
        let locator: String
    }

    static func entry(forRecordID recordID: String) -> Selection? {
        entries.first { $0.leftRecordID == recordID || $0.rightRecordID == recordID }
            .map { Selection(recordID: recordID, entry: $0) }
    }

    /// Resolves only the enclosing region for a nucleus without its own record.
    static func containingRecordID(for conceptID: String, side: Side) -> String? {
        guard let parentID = entries.first(where: { $0.id == conceptID })?.parentID,
              let parent = entries.first(where: { $0.id == parentID }) else { return nil }
        switch side {
        case .left: return parent.leftRecordID
        case .right: return parent.rightRecordID
        }
    }

    static let entries = [
        Entry(
            id: "H",
            preferredName: "Hypothalamus",
            aliases: ["Left Hypothalamus", "Right Hypothalamus"],
            sourceIDs: [
                147, 149, 150, 160, 181, 192, 193, 194, 196, 207, 227, 228, 229, 230,
                232, 243, 244, 245, 255, 256, 268, 275, 297, 304, 305, 306, 307, 308
            ],
            leftRecordID: "LeftHypothalamus",
            rightRecordID: "RightHypothalamus",
            parentID: nil,
            location: "Deep in the forebrain.",
            description: "The hypothalamus contains several distinct groups of nerve cells called nuclei.",
            function: "One of its nuclei, the SCN, helps set the timing of daily rhythms throughout the body.",
            related: [
                Related(
                    id: "S",
                    reason: "The suprachiasmatic nucleus (SCN) sits near the front of the hypothalamus.",
                    citationKeys: ["Human", "SCNref"]
                ),
                Related(
                    id: "D",
                    reason: "The dorsomedial hypothalamic nucleus (DMH) is another nucleus within this region.",
                    citationKeys: ["Human"]
                )
            ],
            citationKeys: ["AtlasH", "Human", "SCNref"]
        ),
        Entry(
            id: "S",
            preferredName: "Suprachiasmatic nucleus",
            aliases: ["SCN"],
            sourceIDs: [196], // Temporary #111 negative control
            leftRecordID: nil,
            rightRecordID: nil,
            parentID: "H",
            location: "Near the front of the hypothalamus.",
            description: "The SCN is a group of nerve cells that acts as the body’s central clock.",
            function: "It helps keep many bodily rhythms in step with a roughly 24-hour cycle.",
            related: [
                Related(
                    id: "H",
                    reason: "The atlas groups the SCN with the rest of the hypothalamus on each side.",
                    citationKeys: ["AtlasH", "Human"]
                )
            ],
            citationKeys: ["AtlasH", "Human", "SCNref"]
        ),
        Entry(
            id: "D",
            preferredName: "Dorsomedial hypothalamic nucleus",
            aliases: ["DMH"],
            sourceIDs: [229],
            leftRecordID: nil,
            rightRecordID: nil,
            parentID: "H",
            location: "Within the hypothalamus.",
            description: "The DMH and the suprachiasmatic nucleus (SCN) are separate groups of nerve cells.",
            function: "In rats, the DMH may help link the daily clock to changes in arousal.",
            related: [
                Related(
                    id: "H",
                    reason: "The atlas includes the DMH in the hypothalamus group on each side.",
                    citationKeys: ["AtlasH", "Human"]
                ),
                Related(
                    id: "L",
                    reason: "Researchers propose that in rats the DMH may act as a relay between the SCN and the locus coeruleus.",
                    citationKeys: ["AJ"]
                )
            ],
            citationKeys: ["AtlasH", "Human", "AJ"]
        ),
        Entry(
            id: "L",
            preferredName: "Locus coeruleus",
            aliases: ["LC", "nucleus coeruleus"],
            sourceIDs: [589],
            leftRecordID: "LeftROI589",
            rightRecordID: "RightROI589",
            parentID: nil,
            location: "In the brainstem.",
            description: "The LC contains nerve cells that use the chemical messenger noradrenaline.",
            function: "The LC helps regulate arousal. In anaesthetised rats, average LC firing varied with daily phase. "
                + "In a separate study, LC activity rose briefly before rhesus monkeys responded in a choice task.",
            related: [
                Related(
                    id: "D",
                    reason: "In rats, the dorsomedial hypothalamic nucleus (DMH) may relay the influence of the brain’s clock (SCN) on LC activity.",
                    citationKeys: ["AJ"]
                )
            ],
            citationKeys: ["AtlasL", "AJ", "Cl"]
        )
    ]

    static let citations = [
        Citation(
            key: "AtlasH",
            bibliography: "NextBrain. UCL Research Data Repository.",
            identifier: "10.5522/04/24243835",
            locator: "Brain Map #57, forebrain audit (7660121428). Hypothalamus group, 28 labels including 160 and 229."
        ),
        Citation(
            key: "AtlasL",
            bibliography: "NextBrain. UCL Research Data Repository.",
            identifier: "10.5522/04/24243835",
            locator: "Brain Map #57, brainstem audit (7660131302). Row 589, paired records."
        ),
        Citation(
            key: "Human",
            bibliography: "Neudorfer et al. A high-resolution in vivo magnetic resonance imaging atlas of the human hypothalamic region. Scientific Data (2020).",
            identifier: "PMC7492465",
            locator: "Fig. 5, labels SCh and DM."
        ),
        Citation(
            key: "SCNref",
            bibliography: "Ma and Morrison. Neuroanatomy, Nucleus Suprachiasmatic. StatPearls (2023).",
            identifier: "NBK546664",
            locator: "Opening paragraph (PMID 31536270)."
        ),
        Citation(
            key: "AJ",
            bibliography: "Aston-Jones et al. A neural circuit for circadian regulation of arousal. Nature Neuroscience (2001).",
            identifier: "11426230",
            locator: "Abstract and Figs. 3–8, especially Fig. 8 for daily phase in rats."
        ),
        Citation(
            key: "Cl",
            bibliography: "Clayton et al. Phasic activation of monkey locus ceruleus neurons by simple decisions in a forced-choice task. Journal of Neuroscience (2004).",
            identifier: "15525776",
            locator: "Results, Figs. 2–3 (2b–c and 3a–b), rhesus monkeys."
        )
    ]
}
