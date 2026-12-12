import XCTest
@testable import BrainMap

final class AnatomyContentV1Tests: XCTestCase {
    private typealias Pilot = AnatomyContentV1

    // Independent #111 RD-02 fixture, frozen before reading the bundled content.
    private struct Expected {
        let name: String
        let aliases: [String]
        let sources: [Int]
        let left: String?
        let right: String?
        let parent: String?
        let citations: [String]
        let related: Set<String>
    }

    private let expected: [String: Expected] = [
        "H": Expected(
            name: "Hypothalamus", aliases: ["Left Hypothalamus", "Right Hypothalamus"],
            sources: [
                147, 149, 150, 160, 181, 192, 193, 194, 196, 207, 227, 228, 229, 230,
                232, 243, 244, 245, 255, 256, 268, 275, 297, 304, 305, 306, 307, 308
            ],
            left: "LeftHypothalamus", right: "RightHypothalamus", parent: nil,
            citations: ["AtlasH", "Human", "SCNref"], related: ["S", "D"]
        ),
        "S": Expected(
            name: "Suprachiasmatic nucleus", aliases: ["SCN"], sources: [160],
            left: nil, right: nil, parent: "H",
            citations: ["AtlasH", "Human", "SCNref"], related: ["H"]
        ),
        "D": Expected(
            name: "Dorsomedial hypothalamic nucleus", aliases: ["DMH"], sources: [229],
            left: nil, right: nil, parent: "H",
            citations: ["AtlasH", "Human", "AJ"], related: ["H", "L"]
        ),
        "L": Expected(
            name: "Locus coeruleus", aliases: ["LC", "nucleus coeruleus"], sources: [589],
            left: "LeftROI589", right: "RightROI589", parent: nil,
            citations: ["AtlasL", "AJ", "Cl"], related: ["D"]
        )
    ]

    private let identifiers = [
        "AtlasH": "10.5522/04/24243835", "AtlasL": "10.5522/04/24243835",
        "Human": "PMC7492465", "SCNref": "NBK546664", "AJ": "11426230", "Cl": "15525776"
    ]

    func testFrozenConceptsAndOfflineCitations() throws {
        XCTAssertEqual(Pilot.version, 1)
        XCTAssertEqual(Pilot.entries.count, 4)
        XCTAssertEqual(Set(Pilot.entries.map(\.id)), Set(expected.keys))
        XCTAssertEqual(Pilot.citations.count, identifiers.count)
        XCTAssertEqual(Set(Pilot.citations.map(\.key)), Set(identifiers.keys))
        for citation in Pilot.citations {
            XCTAssertEqual(citation.identifier, identifiers[citation.key])
            assertText(citation.bibliography)
            assertText(citation.locator)
        }
        let group = try XCTUnwrap(Pilot.citations.first { $0.key == "AtlasH" })
        let locus = try XCTUnwrap(Pilot.citations.first { $0.key == "AtlasL" })
        XCTAssertNotEqual(group.locator, locus.locator)
        XCTAssertTrue(group.locator.contains("7660121428"))
        XCTAssertTrue(locus.locator.contains("7660131302"))
        let clock = try XCTUnwrap(Pilot.citations.first { $0.key == "SCNref" })
        XCTAssertTrue((clock.bibliography + clock.locator).contains("31536270"))

        for entry in Pilot.entries {
            let row = try XCTUnwrap(expected[entry.id])
            XCTAssertEqual(entry.preferredName, row.name)
            XCTAssertEqual(entry.aliases, row.aliases)
            XCTAssertEqual(entry.sourceIDs, row.sources)
            XCTAssertEqual(entry.leftRecordID, row.left)
            XCTAssertEqual(entry.rightRecordID, row.right)
            XCTAssertEqual(entry.parentID, row.parent)
            XCTAssertEqual(entry.citationKeys, row.citations)
            assertText(entry.location)
            assertText(entry.description)
            assertText(entry.function)
            XCTAssertEqual(Set(entry.related.map(\.id)), row.related)
            XCTAssertEqual(entry.related.count, row.related.count)
            for link in entry.related {
                assertText(link.reason)
                XCTAssertFalse(link.citationKeys.isEmpty)
                XCTAssertTrue(Set(link.citationKeys).isSubset(of: entry.citationKeys))
            }
        }
    }

    private func assertText(_ text: String, line: UInt = #line) {
        XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, line: line)
    }

    func testDirectSelectionKeepsRecordAndSharesNarrative() throws {
        for (concept, left, right) in [
            ("H", "LeftHypothalamus", "RightHypothalamus"),
            ("L", "LeftROI589", "RightROI589")
        ] {
            let original = try XCTUnwrap(Pilot.entries.first { $0.id == concept })
            for record in [left, right] {
                let selection = try XCTUnwrap(Pilot.entry(forRecordID: record))
                XCTAssertEqual(selection.recordID, record)
                XCTAssertEqual(selection.entry, original)
            }
        }
    }

    func testParentOnlyConceptsRequireASideAndNeverSelectAMesh() {
        for id in ["S", "D"] {
            XCTAssertEqual(Pilot.containingRecordID(for: id, side: .left), "LeftHypothalamus")
            XCTAssertEqual(Pilot.containingRecordID(for: id, side: .right), "RightHypothalamus")
        }
        for id in ["H", "L", "SCN", "DMH", "160", "229", "unknown"] {
            XCTAssertNil(Pilot.containingRecordID(for: id, side: .left))
            XCTAssertNil(Pilot.containingRecordID(for: id, side: .right))
        }
        let invalid = [
            "LeftROI160", "RightROI160", "LeftROI229", "RightROI229", "LeftROI196", "RightROI196",
            "160", "229", "589", "leftroi589", "LeftROI589 ", "ROI589", "unknown", ""
        ]
        let names = expected.values.flatMap { [$0.name] + $0.aliases }
        for id in invalid + Array(expected.keys) + names {
            XCTAssertNil(Pilot.entry(forRecordID: id), id)
        }
    }

    // #57 at f3999a1, reconstructed from surface_spec and inner_spec without staged geometry.
    private var catalogue: Set<String> {
        let groups = [
            "Hippocampus", "Amygdala", "Thalamus", "Hypothalamus", "Caudate", "Putamen",
            "GlobusPallidusExternal", "GlobusPallidusInternal", "VentralPallidum", "Accumbens",
            "SubthalamicNucleus", "LateralVentricle"
        ]
        let paired = [
            114, 208, 386, 535, 624,
            310, 352, 385, 401, 403, 412, 414, 415, 435, 447, 451, 464, 468, 469, 496, 498,
            499, 507, 515, 520, 525, 526, 527, 528, 531, 541, 542, 543, 546, 581, 589, 591,
            592, 598, 599, 600, 610, 630, 645, 647, 649, 654, 655, 659, 660, 666, 669, 671,
            677, 682, 683, 685, 687, 689, 690, 693, 694, 695, 697, 703, 717, 724, 725, 726,
            731, 755, 756, 765, 771, 779, 827, 828, 829, 844
        ]
        let midline = [161, 436, 465, 471, 521, 586]
        let exterior = ["LeftHemisphere", "RightHemisphere", "Cerebellum", "BrainstemShell"]
        let bilateral = (groups + paired.map { "ROI\($0)" }).flatMap { ["Left" + $0, "Right" + $0] }
        return Set(exterior + bilateral + midline.map { "ROI\($0)" })
    }

    func testCatalogueCoverageAndMissingContent() {
        let baseline = catalogue
        XCTAssertEqual(baseline.count, 192)
        let covered: Set<String> = ["LeftHypothalamus", "RightHypothalamus", "LeftROI589", "RightROI589"]
        let missing = baseline.subtracting(covered)
        XCTAssertEqual(missing.count, 188)
        XCTAssertEqual(Set(baseline.filter { Pilot.entry(forRecordID: $0) != nil }), covered)
        for record in missing {
            XCTAssertNil(Pilot.entry(forRecordID: record), record)
        }
    }

    private enum Fault: Hashable {
        case duplicateConcept, missingConcept, duplicateRecord, unexpectedRecord
        case parent, related, duplicateCitation, unresolvedCitation
    }

    private func faults(
        _ entries: [Pilot.Entry], citations: [Pilot.Citation] = Pilot.citations
    ) -> Set<Fault> {
        var result = Set<Fault>()
        let concepts = Set(entries.map(\.id))
        let keys = Set(citations.map(\.key))
        if concepts.count != entries.count { result.insert(.duplicateConcept) }
        if concepts != Set(expected.keys) { result.insert(.missingConcept) }
        if keys.count != citations.count { result.insert(.duplicateCitation) }

        var records = Set<String>()
        for entry in entries {
            let row = expected[entry.id]
            for record in [entry.leftRecordID, entry.rightRecordID].compactMap({ $0 }) {
                if !records.insert(record).inserted { result.insert(.duplicateRecord) }
            }
            if entry.leftRecordID != row?.left || entry.rightRecordID != row?.right {
                result.insert(.unexpectedRecord)
            }
            if entry.parentID != row?.parent || entry.parentID.map({ !concepts.contains($0) }) == true {
                result.insert(.parent)
            }
            let referenced = Set(entry.related.map(\.id))
            if referenced != row?.related || !referenced.isSubset(of: concepts) {
                result.insert(.related)
            }
            for list in [entry.citationKeys] + entry.related.map(\.citationKeys) {
                let unique = Set(list)
                if unique.count != list.count { result.insert(.duplicateCitation) }
                if list.isEmpty || !unique.isSubset(of: keys) { result.insert(.unresolvedCitation) }
            }
        }
        return result
    }

    func testRejectsMissingConceptAndDuplicateKeys() throws {
        let entries = Pilot.entries
        let citations = Pilot.citations
        XCTAssertEqual(faults(entries), [])
        let scn = try XCTUnwrap(entries.first { $0.id == "S" })
        XCTAssertTrue(faults(entries.filter { $0.id != "S" }).contains(.missingConcept))
        XCTAssertEqual(faults(entries + [scn]), [.duplicateConcept])
        let first = try XCTUnwrap(citations.first)
        XCTAssertEqual(faults(entries, citations: citations + [first]), [.duplicateCitation])
        XCTAssertEqual(faults(entries, citations: citations.filter { $0.key != "AJ" }), [.unresolvedCitation])
    }

    func testRejectsDirectNucleiAndBrokenReferences() throws {
        for (id, invented) in [("S", "LeftROI160"), ("D", "LeftROI229")] {
            let source = try XCTUnwrap(Pilot.entries.first { $0.id == id })
            let other = Pilot.entries.filter { $0.id != id }
            func replacing(
                left: String? = nil, parent: String = "H", link: Pilot.Related? = nil,
                citations: [String]? = nil
            ) -> Set<Fault> {
                let copy = Pilot.Entry(
                    id: source.id, preferredName: source.preferredName, aliases: source.aliases,
                    sourceIDs: source.sourceIDs, leftRecordID: left, rightRecordID: source.rightRecordID,
                    parentID: parent, location: source.location, description: source.description,
                    function: source.function, related: link.map { [$0] } ?? source.related,
                    citationKeys: citations ?? source.citationKeys
                )
                return faults(other + [copy])
            }

            XCTAssertEqual(replacing(), [])
            XCTAssertEqual(replacing(left: invented), [.unexpectedRecord])
            XCTAssertEqual(replacing(left: "LeftHypothalamus"), [.unexpectedRecord, .duplicateRecord])
            XCTAssertEqual(replacing(parent: "missing"), [.parent])
            XCTAssertEqual(replacing(citations: ["missing"]), [.unresolvedCitation])
            XCTAssertEqual(replacing(citations: ["Human", "Human"]), [.duplicateCitation])
            let broken = Pilot.Related(id: "missing", reason: "Fixture", citationKeys: ["Human"])
            XCTAssertEqual(replacing(link: broken), [.related])
            let uncited = Pilot.Related(id: "H", reason: "Fixture", citationKeys: ["missing"])
            XCTAssertTrue(replacing(link: uncited).contains(.unresolvedCitation))
        }
    }
}
