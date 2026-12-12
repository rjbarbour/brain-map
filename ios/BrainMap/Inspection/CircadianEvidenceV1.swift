/// Offline catalogue from #114. Record order has no directional meaning.
enum CircadianEvidenceV1 {
    static let version = 1

    enum Concept: String, CaseIterable {
        case H, S, D, L
    }

    enum Geometry: Equatable {
        case grouped(count: Int, left: String, right: String)
        case member(label: Int, of: Concept)
        case paired(label: Int, left: String, right: String)
    }

    /// Only the two projection cases describe directed anatomical projections.
    enum Kind: Equatable {
        case identity(Concept, geometry: Geometry)
        case containment(Concept, within: Concept)
        case regionalProjection(from: Concept, to: Concept)
        case dendriticFieldProjection(caudal: Concept, landmark: Concept)
        case proposedInfluence(from: Concept, possibleRelay: Concept, activity: Concept)
        case phaseAssociation(Concept)
        case perturbation(region: Concept, activity: Concept)
        case taskAssociation(Concept)
    }

    enum Population {
        case catalogue, human, rat, rhesusMonkey
    }

    enum Method {
        case atlasIdentity, sectionsAndMRI, tracing, tracingAndLesions
        case unitRecordings, groupComparison, taskRecordings
    }

    enum Confidence {
        case moderate, moderateToHigh, high, highWithinStudy, highWithinTask
    }

    struct Record: Equatable {
        let id: String
        let kind: Kind
        let population: Population
        let method: Method
        let confidence: Confidence
        let qualifications: String
        /// Source keys mapped to locators specific to this case.
        let citations: [String: String]
    }

    static func record(id: String) -> Record? {
        records.first { $0.id == id }
    }

    static let sources = [
        "AtlasH": "https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660121428",
        "AtlasL": "https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660131302",
        "You": "DOI 10.3233/THC-228003",
        "Neudorfer": "PMC7492465",
        "Makris": "PMC3575213",
        "SCNBackground": "NBK546664",
        "AJ": "PMID 11426230",
        "Ch": "PMID 14627654",
        "DS": "PMID 15561433",
        "GA": "PMID 18614159",
        "Cl": "PMID 15525776"
    ]

    static let records: [Record] = [
        Record(
            id: "N1",
            kind: .identity(.H, geometry: .grouped(
                count: 28, left: "LeftHypothalamus", right: "RightHypothalamus"
            )),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Hypothalamus. Preserve the supplied side without inferring asymmetry.",
            citations: ["AtlasH": "Hypothalamus row and grouped names including 196"]
        ),
        Record(
            id: "N2",
            kind: .identity(.S, geometry: .member(label: 160, of: .H)),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Suprachiasmatic nucleus (SCN). Use only the supplied side of H.",
            citations: ["AtlasH": "Hypothalamus grouped name 160"]
        ),
        Record(
            id: "N3",
            kind: .identity(.D, geometry: .member(label: 229, of: .H)),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Dorsomedial hypothalamic nucleus (DMH). Use only the supplied side of H.",
            citations: ["AtlasH": "Hypothalamus grouped name 229"]
        ),
        Record(
            id: "N4",
            kind: .identity(.L, geometry: .paired(label: 589, left: "LeftROI589", right: "RightROI589")),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Locus coeruleus (LC). Preserve the supplied side without inferring asymmetry.",
            citations: ["AtlasL": "Row 589 and pair convention"]
        ),
        Record(
            id: "C1",
            kind: .containment(.S, within: .H),
            population: .human, method: .sectionsAndMRI, confidence: .high,
            qualifications: "Location only. No signal direction.",
            citations: [
                "You": "Table 1", "Neudorfer": "Fig 5", "Makris": "Fig 4 and accompanying results",
                "SCNBackground": "Opening paragraph (secondary)"
            ]
        ),
        Record(
            id: "C2",
            kind: .containment(.D, within: .H),
            population: .human, method: .sectionsAndMRI, confidence: .high,
            qualifications: "Location only. No signal direction.",
            citations: ["You": "Table 1", "Neudorfer": "Fig 5", "Makris": "Fig 4 and accompanying results"]
        ),
        Record(
            id: "R1",
            kind: .regionalProjection(from: .S, to: .D),
            population: .rat, method: .tracing, confidence: .moderateToHigh,
            qualifications: "Regional projection only. Both endpoints use H geometry.",
            citations: ["AJ": "Figs 5, 7", "Ch": "Fig 5A–B"]
        ),
        Record(
            id: "R2",
            kind: .dendriticFieldProjection(caudal: .D, landmark: .L),
            population: .rat, method: .tracing, confidence: .moderate,
            qualifications: "H and L mark regions. The LC dendritic field overlaps another nucleus. "
                + "Sampling site and LC definition vary, including sampling core and field together. "
                + "No precise LC core or ROI589 termination established.",
            citations: [
                "DS": "Fig 3A,E–F, Table 4 and Discussion on technical limitations",
                "GA": "Fig 5", "Ch": "Discussion on sparse DMH input to LC"
            ]
        ),
        Record(
            id: "R3",
            kind: .proposedInfluence(from: .S, possibleRelay: .D, activity: .L),
            population: .rat, method: .tracingAndLesions, confidence: .moderate,
            qualifications: "Proposed indirect influence on daily LC firing. Other relays may contribute. "
                + "No direct projection, synaptic contact or fixed synapse count established.",
            citations: ["AJ": "Figs 3–8"]
        ),
        Record(
            id: "F1",
            kind: .phaseAssociation(.L),
            population: .rat, method: .unitRecordings, confidence: .highWithinStudy,
            qualifications: "Higher mean firing in the active phase under anaesthesia, including in "
                + "constant darkness. No continuous single-cell trace.",
            citations: ["AJ": "Fig 8a–b"]
        ),
        Record(
            id: "F2",
            kind: .perturbation(region: .D, activity: .L),
            population: .rat, method: .groupComparison, confidence: .highWithinStudy,
            qualifications: "The group light–dark firing difference disappeared after bilateral DMH-region "
                + "lesions. No additional projection or synaptic sign inferred.",
            citations: ["AJ": "Fig 8c"]
        ),
        Record(
            id: "A1",
            kind: .taskAssociation(.L),
            population: .rhesusMonkey, method: .taskRecordings, confidence: .highWithinTask,
            qualifications: "Brief firing increases before lever release in a choice task aligned more "
                + "closely with the response than the cue. No destination, speed or transit time inferred.",
            citations: ["Cl": "Figs 2b–c, 3a–b"]
        )
    ]
}
