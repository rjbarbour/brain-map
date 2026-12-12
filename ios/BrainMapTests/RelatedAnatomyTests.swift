import XCTest
@testable import BrainMap

final class RelatedAnatomyTests: XCTestCase {
    private typealias Content = AnatomyContentV1
    private typealias Link = Content.Related
    private typealias Match = AnatomyRelationshipLookup.Match

    private func matches(
        _ source: String,
        entries: [Content.Entry] = Content.entries,
        citations: [Content.Citation] = Content.citations
    ) -> [Match] {
        AnatomyRelationshipLookup.matches(from: source, entries: entries, citations: citations)
    }

    private func entry(_ id: String) throws -> Content.Entry {
        try XCTUnwrap(Content.entries.first { $0.id == id })
    }

    private func copy(
        _ entry: Content.Entry, id: String? = nil, name: String? = nil, related: [Link]? = nil,
        citationKeys: [String]? = nil
    ) -> Content.Entry {
        Content.Entry(
            id: id ?? entry.id, preferredName: name ?? entry.preferredName, aliases: entry.aliases,
            sourceIDs: entry.sourceIDs, leftRecordID: entry.leftRecordID, rightRecordID: entry.rightRecordID,
            parentID: entry.parentID, location: entry.location, description: entry.description,
            function: entry.function, related: related ?? entry.related, citationKeys: citationKeys ?? entry.citationKeys
        )
    }

    func testSixAuthoredLinksPreserveOrderReasonsTargetsAndGlobalEvidence() throws {
        // Reading links only. The two AJ explanations describe the same proposed
        // indirect role in rats, not reciprocal projections.
        let expected: [(String, [(String, [String])])] = [
            ("H", [("S", ["Human", "SCNref"]), ("D", ["Human"])]),
            ("S", [("H", ["AtlasH", "Human"])]),
            ("D", [("H", ["AtlasH", "Human"]), ("L", ["AJ"])]),
            ("L", [("D", ["AJ"])])
        ]
        let entries = Content.entries.reversed().map { copy($0, name: "Same caption") }
        let citations = Array(Content.citations.reversed())
        let originalEntries = entries
        let originalCitations = citations
        for (source, edges) in expected {
            let actual = matches(source, entries: entries, citations: citations)
            XCTAssertEqual(actual.map { $0.target.id }, edges.map { $0.0 }, source)
            let authored = try entry(source).related
            XCTAssertEqual(actual.map(\.relationship), authored)
            for (match, edge) in zip(actual, edges) {
                let (target, keys) = edge
                XCTAssertEqual(match.target, try copy(entry(target), name: "Same caption"))
                XCTAssertEqual(match.relationship.citationKeys, keys)
                XCTAssertFalse(match.relationship.reason.allSatisfy { $0.isWhitespace })
                let references = try keys.map { key in
                    try XCTUnwrap(Content.citations.first { $0.key == key })
                }
                XCTAssertEqual(match.citations, references)
            }
        }
        XCTAssertEqual(entries, originalEntries)
        XCTAssertEqual(citations, originalCitations)
        XCTAssertEqual(try entry("D").citationKeys, ["AtlasH", "Human", "AJ"])
        let dl = try XCTUnwrap(matches("D").last?.relationship.reason)
        let ld = try XCTUnwrap(matches("L").first?.relationship.reason)
        XCTAssertNotEqual(dl, ld)
        for reason in [dl, ld] {
            XCTAssertTrue(reason.contains("rats"))
            XCTAssertTrue(reason.contains("may"))
        }
    }

    func testGlobalEvidenceSurvivesMissingEntryKey() throws {
        let d = try entry("D")
        let local = copy(d, citationKeys: d.citationKeys.filter { $0 != "Human" })
        XCTAssertFalse(local.citationKeys.contains("Human"))
        let entries = Content.entries.map { $0.id == "D" ? local : $0 }
        let actual = matches("D", entries: entries)

        XCTAssertEqual(actual.map(\.target), [try entry("H"), try entry("L")])
        XCTAssertEqual(actual.map(\.relationship), d.related)
        let atlas = try XCTUnwrap(Content.citations.first { $0.key == "AtlasH" })
        let human = try XCTUnwrap(Content.citations.first { $0.key == "Human" })
        let aj = try XCTUnwrap(Content.citations.first { $0.key == "AJ" })
        XCTAssertEqual(actual.map(\.citations), [[atlas, human], [aj]])
    }

    func testNoInferredReverseParentSharedFunctionOrTransitiveLink() throws {
        let d = try entry("D")
        let s = try entry("S")
        let withoutDL = Content.entries.map {
            $0.id == "D" ? copy(d, related: d.related.filter { $0.id != "L" }) : $0
        }
        XCTAssertEqual(matches("D", entries: withoutDL).map { $0.target.id }, ["H"])
        XCTAssertEqual(matches("L", entries: withoutDL).map { $0.target.id }, ["D"])
        XCTAssertEqual(matches("S").map { $0.target.id }, ["H"])
        XCTAssertEqual(s.parentID, "H")
        let empty = Content.entries.map { $0.id == "S" ? copy(s, related: []) : $0 }
        XCTAssertTrue(matches("S", entries: empty + [copy(s, id: "Twin")]).isEmpty)
    }

    func testUnrelatedDuplicateAndMissingSourceDoNotTriggerReverseDiscovery() throws {
        let l = try entry("L")
        let entries = Content.entries.filter { $0.id != "H" }
        XCTAssertTrue(matches("H", entries: entries).isEmpty)
        XCTAssertEqual(matches("H", entries: Content.entries + [l]).map { $0.target.id }, ["S", "D"])
    }

    func testSourceMustBeUniqueNonblankExactConceptID() throws {
        let h = try entry("H")
        for source in ["unknown", "LeftHypothalamus", "SCN", "160", "h", " H "] {
            XCTAssertTrue(matches(source).isEmpty, source)
        }
        for blank in ["", " \t\n"] {
            XCTAssertTrue(matches(blank, entries: Content.entries + [copy(h, id: blank)]).isEmpty)
        }
        XCTAssertTrue(matches("H", entries: Content.entries + [h]).isEmpty)
    }

    func testReorderedAuthoredLinksKeepCustomReasonVerbatim() throws {
        let h = try entry("H")
        let custom = Link(id: "D", reason: "  Fixture reason.\n", citationKeys: ["Human"])
        let hs = try XCTUnwrap(h.related.first { $0.id == "S" })
        let entries = [copy(h, related: [custom, hs]), try entry("S"), try entry("D")]
        XCTAssertEqual(matches("H", entries: entries).map(\.relationship), [custom, hs])
    }

    func testMissingOrAmbiguousTargetDoesNotHideSibling() throws {
        let s = try entry("S")
        for entries in [Content.entries.filter { $0.id != "S" }, Content.entries + [s]] {
            XCTAssertEqual(matches("H", entries: entries).map { $0.target.id }, ["D"])
        }
    }

    func testMissingOrAmbiguousGlobalKeyRejectsWholeLinkOnly() throws {
        let scn = try XCTUnwrap(Content.citations.first { $0.key == "SCNref" })
        for citations in [Content.citations.filter { $0.key != "SCNref" }, Content.citations + [scn]] {
            XCTAssertEqual(matches("H", citations: citations).map { $0.target.id }, ["D"])
        }
        let withoutHuman = Content.citations.filter { $0.key != "Human" }
        XCTAssertEqual(matches("D", citations: withoutHuman).map { $0.target.id }, ["L"])
    }

    func testInvalidRelationsAreOmittedIncludingEveryOccurrenceOfRepeatedTarget() throws {
        let h = try entry("H")
        let s = try entry("S")
        let hs = try XCTUnwrap(h.related.first { $0.id == "S" })
        let hd = try XCTUnwrap(h.related.first { $0.id == "D" })
        let blank = " \n"
        let blankCitation = Content.Citation(key: blank, bibliography: "Fixture", identifier: "ID", locator: "Page")
        let citations = Content.citations + [blankCitation]
        let others = Content.entries.filter { $0.id != "H" } + [copy(s, id: blank)]
        let invalid: [[Link]] = [
            [Link(id: blank, reason: hs.reason, citationKeys: hs.citationKeys)],
            [Link(id: "H", reason: hs.reason, citationKeys: hs.citationKeys)],
            [hs, Link(id: "S", reason: "Another reason", citationKeys: ["Human"])],
            [hs, Link(id: "S", reason: blank, citationKeys: hs.citationKeys)],
            [Link(id: "S", reason: blank, citationKeys: hs.citationKeys)],
            [Link(id: "S", reason: hs.reason, citationKeys: [])],
            [Link(id: "S", reason: hs.reason, citationKeys: ["Human", blank])],
            [Link(id: "S", reason: hs.reason, citationKeys: ["Human", "Human"])],
            [Link(id: "S", reason: hs.reason, citationKeys: ["Human", "scnref"])]
        ]
        for links in invalid {
            let entries = others + [copy(h, related: links + [hd])]
            let actual = matches("H", entries: entries, citations: citations)
            XCTAssertEqual(actual.map(\.relationship), [hd], "\(links)")
        }
    }

    func testDistinctKeysSharingOneDOIRetainRelationKeyOrder() throws {
        let h = try entry("H")
        let atlasH = try XCTUnwrap(Content.citations.first { $0.key == "AtlasH" })
        let atlasL = try XCTUnwrap(Content.citations.first { $0.key == "AtlasL" })
        XCTAssertEqual(atlasH.identifier, atlasL.identifier)
        let link = Link(id: "S", reason: "Fixture", citationKeys: ["AtlasL", "AtlasH"])
        let entries = [copy(h, related: [link]), try entry("S")]
        let actual = matches("H", entries: entries, citations: [atlasH, atlasL])
        XCTAssertEqual(actual.map(\.citations), [[atlasL, atlasH]])
    }
}
