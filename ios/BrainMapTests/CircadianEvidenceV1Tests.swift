import XCTest
@testable import BrainMap

final class CircadianEvidenceV1Tests: XCTestCase {
    private typealias Evidence = CircadianEvidenceV1

    // Frozen independently from #114, comment 7661075435, in #152 table order.
    private let expected: [Evidence.Record] = [
        .init(
            id: "N1", kind: .identity(.H, geometry: .grouped(
                count: 28, left: "LeftHypothalamus", right: "RightHypothalamus"
            )),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Hypothalamus. Preserve the supplied side without inferring asymmetry.",
            citations: ["AtlasH": "Hypothalamus row and grouped names including 196"]
        ),
        .init(
            id: "N2", kind: .identity(.S, geometry: .member(label: 160, of: .H)),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Suprachiasmatic nucleus (SCN). Use only the supplied side of H.",
            citations: ["AtlasH": "Hypothalamus grouped name 160"]
        ),
        .init(
            id: "N3", kind: .identity(.D, geometry: .member(label: 229, of: .H)),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Dorsomedial hypothalamic nucleus (DMH). Use only the supplied side of H.",
            citations: ["AtlasH": "Hypothalamus grouped name 229"]
        ),
        .init(
            id: "N4", kind: .identity(.L, geometry: .paired(
                label: 589, left: "LeftROI589", right: "RightROI589"
            )),
            population: .catalogue, method: .atlasIdentity, confidence: .high,
            qualifications: "Locus coeruleus (LC). Preserve the supplied side without inferring asymmetry.",
            citations: ["AtlasL": "Row 589 and pair convention"]
        ),
        .init(
            id: "C1", kind: .containment(.S, within: .H),
            population: .human, method: .sectionsAndMRI, confidence: .high,
            qualifications: "Location only. No signal direction.",
            citations: [
                "You": "Table 1", "Neudorfer": "Fig 5", "Makris": "Fig 4 and accompanying results",
                "SCNBackground": "Opening paragraph (secondary)"
            ]
        ),
        .init(
            id: "C2", kind: .containment(.D, within: .H),
            population: .human, method: .sectionsAndMRI, confidence: .high,
            qualifications: "Location only. No signal direction.",
            citations: ["You": "Table 1", "Neudorfer": "Fig 5", "Makris": "Fig 4 and accompanying results"]
        ),
        .init(
            id: "R1", kind: .regionalProjection(from: .S, to: .D),
            population: .rat, method: .tracing, confidence: .moderateToHigh,
            qualifications: "Regional projection only. Both endpoints use H geometry.",
            citations: ["AJ": "Figs 5, 7", "Ch": "Fig 5A–B"]
        ),
        .init(
            id: "R2", kind: .dendriticFieldProjection(caudal: .D, landmark: .L),
            population: .rat, method: .tracing, confidence: .moderate,
            qualifications: "H and L mark regions. The LC dendritic field overlaps another nucleus. "
                + "Sampling site and LC definition vary, including sampling core and field together. "
                + "No precise LC core or ROI589 termination established.",
            citations: [
                "DS": "Fig 3A,E–F, Table 4 and Discussion on technical limitations",
                "GA": "Fig 5", "Ch": "Discussion on sparse DMH input to LC"
            ]
        ),
        .init(
            id: "R3", kind: .proposedInfluence(from: .S, possibleRelay: .D, activity: .L),
            population: .rat, method: .tracingAndLesions, confidence: .moderate,
            qualifications: "Proposed indirect influence on daily LC firing. Other relays may contribute. "
                + "No direct projection, synaptic contact or fixed synapse count established.",
            citations: ["AJ": "Figs 3–8"]
        ),
        .init(
            id: "F1", kind: .phaseAssociation(.L),
            population: .rat, method: .unitRecordings, confidence: .highWithinStudy,
            qualifications: "Higher mean firing in the active phase under anaesthesia, including in "
                + "constant darkness. No continuous single-cell trace.",
            citations: ["AJ": "Fig 8a–b"]
        ),
        .init(
            id: "F2", kind: .perturbation(region: .D, activity: .L),
            population: .rat, method: .groupComparison, confidence: .highWithinStudy,
            qualifications: "The group light–dark firing difference disappeared after bilateral DMH-region "
                + "lesions. No additional projection or synaptic sign inferred.",
            citations: ["AJ": "Fig 8c"]
        ),
        .init(
            id: "A1", kind: .taskAssociation(.L),
            population: .rhesusMonkey, method: .taskRecordings, confidence: .highWithinTask,
            qualifications: "Brief firing increases before lever release in a choice task aligned more "
                + "closely with the response than the cue. No destination, speed or transit time inferred.",
            citations: ["Cl": "Figs 2b–c, 3a–b"]
        )
    ]

    func testCompleteOrderedCatalogue() {
        XCTAssertEqual(Evidence.version, 1)
        XCTAssertEqual(Set(Evidence.Concept.allCases.map(\.rawValue)), ["H", "S", "D", "L"])
        XCTAssertEqual(Set(Evidence.records.map(\.id)).count, 12)
        XCTAssertEqual(Evidence.records.map(\.id), expected.map(\.id))
        for (actual, frozen) in zip(Evidence.records, expected) {
            XCTAssertEqual(actual, frozen, frozen.id)
        }
    }

    func testOfflineSourcesAndReferences() {
        XCTAssertEqual(Evidence.sources, [
            "AtlasH": "https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660121428", "AtlasL": "https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660131302",
            "You": "DOI 10.3233/THC-228003", "Neudorfer": "PMC7492465",
            "Makris": "PMC3575213", "SCNBackground": "NBK546664",
            "AJ": "PMID 11426230", "Ch": "PMID 14627654", "DS": "PMID 15561433",
            "GA": "PMID 18614159", "Cl": "PMID 15525776"
        ])
        XCTAssertEqual(Set(Evidence.records.flatMap { $0.citations.keys }), Set(Evidence.sources.keys))
    }

    func testWithheldAndUnknownIDsHaveNoRecord() {
        // Withholding is a catalogue decision and cannot establish biological absence.
        let excluded = [
            "C3", "C4", "R6", "R7", "P2", "P3", "P4", "P5",
            "A2", "A3", "A4", "A5", "A6", "A7", "G1", "G2"
        ]
        let unresolved = ["R4", "R5", "P1"]
        for id in excluded + unresolved + ["unknown"] {
            XCTAssertNil(Evidence.record(id: id), id)
        }
    }

    func testReverseReadingPreservesRolesByID() {
        for frozen in expected.reversed() {
            XCTAssertEqual(Evidence.record(id: frozen.id), frozen, frozen.id)
        }
    }

    func testFrozenRecordRejectsFlattenedRelay() throws {
        let actual = try XCTUnwrap(Evidence.record(id: "R3"))
        let frozen = try XCTUnwrap(expected.first { $0.id == "R3" })
        // Change only the role tuple in a disposable copy.
        let flattened = Evidence.Record(
            id: actual.id, kind: .regionalProjection(from: .S, to: .L),
            population: actual.population, method: actual.method, confidence: actual.confidence,
            qualifications: actual.qualifications, citations: actual.citations
        )
        XCTAssertEqual(actual, frozen)
        XCTAssertNotEqual(flattened, frozen)
    }
}
