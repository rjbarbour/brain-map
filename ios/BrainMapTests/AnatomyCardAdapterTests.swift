import XCTest
@testable import BrainMap

final class AnatomyCardAdapterTests: XCTestCase {
    private typealias Adapter = AnatomyCardAdapter
    private typealias Card = AnatomyCardPresentation

    private func assertReferences(
        _ card: Card?,
        _ expected: [[String]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(card?.content.references.map {
            [$0.key, $0.bibliography, $0.identifier, $0.locator]
        }, expected, file: file, line: line)
    }

    private let locusReferences = [
        ["AtlasL", "NextBrain. UCL Research Data Repository.", "10.5522/04/24243835",
         "Brain Map #57, brainstem audit (7660131302). Row 589, paired records."],
        ["AJ", "Aston-Jones et al. A neural circuit for circadian regulation of arousal. Nature Neuroscience (2001).",
         "11426230", "Abstract and Figs. 3–8, especially Fig. 8 for daily phase in rats."],
        ["Cl", "Clayton et al. Phasic activation of monkey locus ceruleus neurons by simple decisions in a forced-choice task. Journal of Neuroscience (2004).",
         "15525776", "Results, Figs. 2–3 (2b–c and 3a–b), rhesus monkeys."]
    ]

    private let hypothalamusReferences = [
        ["AtlasH", "NextBrain. UCL Research Data Repository.", "10.5522/04/24243835",
         "Brain Map #57, forebrain audit (7660121428). Hypothalamus group, 28 labels including 160 and 229."],
        ["Human", "Neudorfer et al. A high-resolution in vivo magnetic resonance imaging atlas of the human hypothalamic region. Scientific Data (2020).",
         "PMC7492465", "Fig. 5, labels SCh and DM."],
        ["SCNref", "Ma and Morrison. Neuroanatomy, Nucleus Suprachiasmatic. StatPearls (2023).",
         "NBK546664", "Opening paragraph (PMID 31536270)."]
    ]

    private let dorsomedialReferences = [
        ["AtlasH", "NextBrain. UCL Research Data Repository.", "10.5522/04/24243835",
         "Brain Map #57, forebrain audit (7660121428). Hypothalamus group, 28 labels including 160 and 229."],
        ["Human", "Neudorfer et al. A high-resolution in vivo magnetic resonance imaging atlas of the human hypothalamic region. Scientific Data (2020).",
         "PMC7492465", "Fig. 5, labels SCh and DM."],
        ["AJ", "Aston-Jones et al. A neural circuit for circadian regulation of arousal. Nature Neuroscience (2001).",
         "11426230", "Abstract and Figs. 3–8, especially Fig. 8 for daily phase in rats."]
    ]

    func testSelectedLocusCoeruleusUsesTheExactRecordAndItsSide() throws {
        let cases: [(String, Card.Side)] = [
            ("LeftROI589", .left),
            ("RightROI589", .right)
        ]

        for (recordID, side) in cases {
            let card = try XCTUnwrap(Adapter.selected(recordID: recordID, isPreview: false))
            XCTAssertEqual(card.content.conceptID, "L")
            XCTAssertEqual(card.content.name, "Locus coeruleus")
            XCTAssertEqual(card.side, side)
            XCTAssertEqual(card.target, .selected(recordID: recordID))
            XCTAssertEqual(card.content.location, "In the brainstem.")
            XCTAssertEqual(card.content.description,
                           "The LC contains nerve cells that use the chemical messenger noradrenaline.")
            XCTAssertEqual(card.content.function,
                           "The LC helps regulate arousal. In anaesthetised rats, average LC firing varied with daily phase. "
                            + "In a separate study, LC activity rose briefly before rhesus monkeys responded in a choice task.")
            assertReferences(card, locusReferences)
        }
    }

    func testSelectedHypothalamusReturnsOnlyTheSelectedHemisphere() throws {
        let cases: [(String, Card.Side)] = [
            ("LeftHypothalamus", .left),
            ("RightHypothalamus", .right)
        ]

        for (recordID, side) in cases {
            let card = try XCTUnwrap(Adapter.selected(recordID: recordID, isPreview: false))
            XCTAssertEqual(card.content.conceptID, "H")
            XCTAssertEqual(card.content.name, "Hypothalamus")
            XCTAssertEqual(card.side, side)
            XCTAssertEqual(card.target, .selected(recordID: recordID))
            XCTAssertEqual(card.content.location, "Deep in the forebrain.")
            XCTAssertEqual(card.content.description,
                           "The hypothalamus contains several distinct groups of nerve cells called nuclei.")
            XCTAssertEqual(card.content.function,
                           "One of its nuclei, the SCN, helps set the timing of daily rhythms throughout the body.")
            assertReferences(card, hypothalamusReferences)
        }
    }

    func testUnknownSelectionAndPreviewNeverReturnContent() {
        XCTAssertNotNil(Adapter.selected(recordID: "RightROI589", isPreview: false))
        XCTAssertNil(Adapter.selected(recordID: "UncoveredRecord", isPreview: false))
        XCTAssertNil(Adapter.selected(recordID: "LeftROI589", isPreview: true))
        XCTAssertEqual(Adapter.grouped(query: "SCN", isPreview: true), [])
    }

    func testGroupedQueryMatchesSCNAliasAndPreferredNameWithoutInventingSide() throws {
        for query in ["SCN", "Suprachiasmatic nucleus"] {
            let cards = Adapter.grouped(query: query, isPreview: false)
            XCTAssertEqual(cards.count, 1, query)
            let card = try XCTUnwrap(cards.first)
            XCTAssertEqual(card.content.conceptID, "S", query)
            XCTAssertEqual(card.content.name, "Suprachiasmatic nucleus", query)
            XCTAssertNil(card.side, query)
            XCTAssertNil(card.target, query)
            XCTAssertEqual(card.content.location, "Near the front of the hypothalamus.", query)
            XCTAssertEqual(card.content.description,
                           "The SCN is a group of nerve cells that acts as the body’s central clock.", query)
            XCTAssertEqual(card.content.function,
                           "It helps keep many bodily rhythms in step with a roughly 24-hour cycle.", query)
            assertReferences(card, hypothalamusReferences)
        }
    }

    func testGroupedSideQueryOffersOnlyItsContainingHypothalamus() throws {
        let left = try XCTUnwrap(Adapter.grouped(query: "left SCN", isPreview: false).first)
        XCTAssertEqual(left.content.conceptID, "S")
        XCTAssertEqual(left.side, .left)
        XCTAssertEqual(left.target,
                       .containingRegionOnly(recordID: "LeftHypothalamus", title: "Show hypothalamus"))
        assertReferences(left, hypothalamusReferences)

        let right = try XCTUnwrap(Adapter.grouped(conceptID: "S", side: .right, isPreview: false))
        XCTAssertEqual(right.content.conceptID, "S")
        XCTAssertEqual(right.side, .right)
        XCTAssertEqual(right.target,
                       .containingRegionOnly(recordID: "RightHypothalamus", title: "Show hypothalamus"))
        assertReferences(right, hypothalamusReferences)
    }

    func testGroupedDorsomedialNucleusUsesOnlyExplicitRightParentAndCompleteSources() throws {
        let card = try XCTUnwrap(Adapter.grouped(conceptID: "D", side: .right, isPreview: false))
        XCTAssertEqual(card.content.conceptID, "D")
        XCTAssertEqual(card.content.name, "Dorsomedial hypothalamic nucleus")
        XCTAssertEqual(card.side, .right)
        XCTAssertEqual(card.target,
                       .containingRegionOnly(recordID: "RightHypothalamus", title: "Show hypothalamus"))
        XCTAssertEqual(card.content.location, "Within the hypothalamus.")
        XCTAssertEqual(card.content.description,
                       "The DMH and the suprachiasmatic nucleus (SCN) are separate groups of nerve cells.")
        XCTAssertEqual(card.content.function,
                       "In rats, the DMH may help link the daily clock to changes in arousal.")
        assertReferences(card, dorsomedialReferences)
    }

    func testRightDMHQueryResolvesItsRequestedSideAndIdentity() throws {
        let cards = Adapter.grouped(query: "right DMH", isPreview: false)
        XCTAssertEqual(cards.count, 1)
        let card = try XCTUnwrap(cards.first)
        XCTAssertEqual(card.content.conceptID, "D")
        XCTAssertEqual(card.side, .right)
        XCTAssertEqual(card.target,
                       .containingRegionOnly(recordID: "RightHypothalamus", title: "Show hypothalamus"))
        assertReferences(card, dorsomedialReferences)
    }

    func testGroupedLookupRejectsUnknownConceptsAndNeverSelectsDirectRecords() {
        XCTAssertNotNil(Adapter.grouped(query: "SCN", isPreview: false).first)
        XCTAssertNil(Adapter.grouped(conceptID: "missing", side: .left, isPreview: false))
        XCTAssertNil(Adapter.grouped(conceptID: "L", side: .left, isPreview: false))
        XCTAssertNil(Adapter.grouped(conceptID: "H", side: nil, isPreview: false))
        XCTAssertNil(Adapter.grouped(conceptID: "D", side: nil, isPreview: true))
        XCTAssertEqual(Adapter.grouped(query: "LC", isPreview: false), [])
        XCTAssertEqual(Adapter.grouped(query: "Hypothalamus", isPreview: false), [])
        XCTAssertEqual(Adapter.grouped(query: "left right SCN", isPreview: false), [])
        XCTAssertEqual(Adapter.grouped(query: "SCN right", isPreview: false), [])
        XCTAssertEqual(Adapter.grouped(query: "left SC", isPreview: false), [])
        XCTAssertEqual(Adapter.grouped(query: "not an anatomy name", isPreview: false), [])
        XCTAssertNil(Adapter.selected(recordID: "UncoveredRecord", isPreview: false))
    }
}
