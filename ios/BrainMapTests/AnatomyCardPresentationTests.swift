import XCTest
@testable import BrainMap

final class AnatomyCardPresentationTests: XCTestCase {
    private typealias Card = AnatomyCardPresentation
    private typealias Reference = Card.Reference

    // Resolved inputs only. The two atlas citations intentionally share a DOI.
    private let atlasL = Reference(key: "AtlasL", bibliography: "Atlas L", identifier: "10.5522/04/24243835", locator: "Row 589")
    private let atlasH = Reference(key: "AtlasH", bibliography: "Atlas H", identifier: "10.5522/04/24243835", locator: "Rows 160, 229")
    private let human = Reference(key: "Human", bibliography: "Human atlas", identifier: "PMC7492465", locator: "Fig. 5")
    private let scn = Reference(key: "SCNref", bibliography: "SCN source", identifier: "NBK546664", locator: "Opening paragraph")
    private let aj = Reference(key: "AJ", bibliography: "AJ study", identifier: "11426230", locator: " Figs. 3–8\nFig. 8 ")
    private let cl = Reference(key: "Cl", bibliography: "Cl study", identifier: "15525776", locator: "Results, 2b–c")

    // Check every resolved field independently of the input and preserve reference order.
    private func assertContent(
        _ card: Card, id: String, name: String, citations: [[String]],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let content = card.content
        XCTAssertEqual(content.conceptID, id, file: file, line: line)
        XCTAssertEqual(content.name, name, file: file, line: line)
        XCTAssertEqual(content.location, "\(id) location", file: file, line: line)
        XCTAssertEqual(content.description, "\(id) description", file: file, line: line)
        XCTAssertEqual(content.function, "\(id) function", file: file, line: line)
        XCTAssertEqual(content.references.map { [$0.key, $0.bibliography, $0.identifier, $0.locator] },
                       citations, file: file, line: line)
    }

    private let hypothalamusSources = [
        ["AtlasH", "Atlas H", "10.5522/04/24243835", "Rows 160, 229"],
        ["Human", "Human atlas", "PMC7492465", "Fig. 5"],
        ["SCNref", "SCN source", "NBK546664", "Opening paragraph"]
    ]

    func testLocusCoeruleusKeepsExactSideAndRecordThenClearsOnMiss() throws {
        let lc = Card.Resolved(conceptID: "L", name: "Locus coeruleus", location: "L location",
                               description: "L description", function: "L function", references: [atlasL, aj, cl])
        let records: [(String, Card.Side)] = [("LeftROI589", .left), ("RightROI589", .right)]
        for (id, side) in records {
            let card = try XCTUnwrap(Card.make(resolved: lc, selectedRecordID: id, side: side,
                                               containingRecordID: nil, isPreview: false))
            XCTAssertEqual(card.target, .selected(recordID: id))
            XCTAssertEqual(card.side, side)
            assertContent(card, id: "L", name: "Locus coeruleus", citations: [
                ["AtlasL", "Atlas L", "10.5522/04/24243835", "Row 589"],
                ["AJ", "AJ study", "11426230", " Figs. 3–8\nFig. 8 "],
                ["Cl", "Cl study", "15525776", "Results, 2b–c"]
            ])
        }
        XCTAssertNil(Card.make(resolved: nil, selectedRecordID: "OtherRecord", side: .right,
                               containingRecordID: nil, isPreview: false))
    }

    func testHypothalamusSelectionKeepsOnlyTheSelectedRegion() throws {
        let h = Card.Resolved(conceptID: "H", name: "Hypothalamus", location: "H location",
                              description: "H description", function: "H function", references: [atlasH, human, scn])
        let records: [(String, Card.Side)] = [("LeftHypothalamus", .left), ("RightHypothalamus", .right)]
        for (id, side) in records {
            let card = try XCTUnwrap(Card.make(resolved: h, selectedRecordID: id, side: side,
                                               containingRecordID: nil, isPreview: false))
            XCTAssertEqual(card.target, .selected(recordID: id))
            XCTAssertEqual(card.side, side)
            assertContent(card, id: "H", name: "Hypothalamus", citations: hypothalamusSources)
        }
    }

    func testSuprachiasmaticNucleusOffersOnlyExplicitlySidedParent() throws {
        let s = Card.Resolved(conceptID: "S", name: "Suprachiasmatic nucleus", location: "S location",
                              description: "S description", function: "S function", references: [atlasH, human, scn])
        try assertGrouped(s, id: "S", name: "Suprachiasmatic nucleus", citations: hypothalamusSources)
    }

    func testDorsomedialNucleusOffersOnlyExplicitlySidedParent() throws {
        let d = Card.Resolved(conceptID: "D", name: "Dorsomedial hypothalamic nucleus", location: "D location",
                              description: "D description", function: "D function", references: [atlasH, human, aj])
        try assertGrouped(d, id: "D", name: "Dorsomedial hypothalamic nucleus", citations: [
            ["AtlasH", "Atlas H", "10.5522/04/24243835", "Rows 160, 229"],
            ["Human", "Human atlas", "PMC7492465", "Fig. 5"],
            ["AJ", "AJ study", "11426230", " Figs. 3–8\nFig. 8 "]
        ])
    }

    private func assertGrouped(_ input: Card.Resolved, id: String, name: String, citations: [[String]]) throws {
        let parents: [(String, Card.Side)] = [("LeftHypothalamus", .left), ("RightHypothalamus", .right)]
        for (parent, side) in parents {
            let card = try XCTUnwrap(Card.make(resolved: input, selectedRecordID: nil, side: side,
                                               containingRecordID: parent, isPreview: false))
            XCTAssertEqual(card.target, .containingRegionOnly(recordID: parent, title: "Show hypothalamus"))
            XCTAssertEqual(card.side, side)
            assertContent(card, id: id, name: name, citations: citations)
        }
        let unsided = try XCTUnwrap(Card.make(resolved: input, selectedRecordID: nil, side: nil,
                                              containingRecordID: nil, isPreview: false))
        XCTAssertNil(unsided.target)
        XCTAssertNil(unsided.side)
        assertContent(unsided, id: id, name: name, citations: citations)
    }

    func testProceduralPreviewSuppressesEvenPreviouslyValidContent() {
        let lc = Card.Resolved(conceptID: "L", name: "Locus coeruleus", location: "L location",
                               description: "L description", function: "L function", references: [atlasL, aj, cl])
        XCTAssertNotNil(Card.make(resolved: lc, selectedRecordID: "LeftROI589", side: .left,
                                  containingRecordID: nil, isPreview: false))
        XCTAssertNil(Card.make(resolved: lc, selectedRecordID: "LeftROI589", side: .left,
                               containingRecordID: nil, isPreview: true))
    }
}
