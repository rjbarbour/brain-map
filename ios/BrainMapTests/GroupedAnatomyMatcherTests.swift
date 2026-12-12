import XCTest
@testable import BrainMap

final class GroupedAnatomyMatcherTests: XCTestCase {
    private typealias Matcher = GroupedAnatomyMatcher
    private typealias Candidate = Matcher.Candidate
    private typealias Match = Matcher.Match

    private let candidates = [
        Candidate(id: "H", preferredName: "Hypothalamus", aliases: [],
                  parentID: nil, hasDirectRecord: true),
        Candidate(id: "L", preferredName: "Locus coeruleus", aliases: ["LC"],
                  parentID: nil, hasDirectRecord: true),
        Candidate(id: "S", preferredName: "Suprachiasmatic nucleus", aliases: ["SCN"],
                  parentID: "H", hasDirectRecord: false),
        Candidate(id: "D", preferredName: "Dorsomedial hypothalamic nucleus", aliases: ["DMH"],
                  parentID: "H", hasDirectRecord: false)
    ]

    func testExactNamesAndAliasesNormalizeQueryWhitespaceAndCase() {
        for query in ["SCN", " scN ", " sUpRaChIaSmAtIc  \t\n NUCLEUS "] {
            XCTAssertEqual(Matcher.matches(query, in: candidates),
                           [Match(conceptID: "S", requestedSide: nil)], query)
        }
        for query in ["DMH", "Dorsomedial hypothalamic nucleus"] {
            XCTAssertEqual(Matcher.matches(query, in: candidates),
                           [Match(conceptID: "D", requestedSide: nil)], query)
        }
    }

    func testOnlyTheCurrentLeadingSideIsReturned() {
        XCTAssertEqual(Matcher.matches(" LEFT   SCN ", in: candidates),
                       [Match(conceptID: "S", requestedSide: .left)])
        XCTAssertEqual(Matcher.matches("right DMH", in: candidates),
                       [Match(conceptID: "D", requestedSide: .right)])
        XCTAssertEqual(Matcher.matches("RiGhT\tSCN", in: candidates),
                       [Match(conceptID: "S", requestedSide: .right)])
        XCTAssertEqual(Matcher.matches("SCN", in: candidates),
                       [Match(conceptID: "S", requestedSide: nil)])
    }

    func testRejectsIncompleteTermsInvalidSidesAndIdentifiers() {
        for query in [
            "", " \t\n ", "left", "right ", "left right SCN", "left left DMH",
            "SCN right", "leftSCN", "SC", "nucleus", "SCN,", "body clock",
            "S", "D", "H", "source-S", "LC", "Locus coeruleus", "Hypothalamus"
        ] {
            XCTAssertEqual(Matcher.matches(query, in: candidates), [], query)
        }
        XCTAssertEqual(Matcher.matches("SCN", in: []), [])
    }

    func testRequiresNonblankIdentityAndParentAndExcludesDirectRecords() {
        let invalid = [
            Candidate(id: "A", preferredName: "SCN", aliases: [], parentID: nil, hasDirectRecord: false),
            Candidate(id: "B", preferredName: "SCN", aliases: [], parentID: " \n", hasDirectRecord: false),
            Candidate(id: "\t ", preferredName: "SCN", aliases: [], parentID: "H", hasDirectRecord: false),
            Candidate(id: "C", preferredName: "SCN", aliases: ["SCN"], parentID: "H", hasDirectRecord: true)
        ]
        XCTAssertEqual(Matcher.matches("SCN", in: invalid), [])
    }

    func testNormalizesAuthoredTermsAndPreservesPunctuation() {
        let terms = [Candidate(id: "X", preferredName: "  Mixed\t NAME\n", aliases: ["", " a.  \n B "],
                               parentID: "H", hasDirectRecord: false)]
        let expected = [Match(conceptID: "X", requestedSide: nil)]
        XCTAssertEqual(Matcher.matches("mixed name", in: terms), expected)
        XCTAssertEqual(Matcher.matches("A. b", in: terms), expected)
        XCTAssertEqual(Matcher.matches("A b", in: terms), [])
        XCTAssertEqual(Matcher.matches("", in: terms), [])
    }

    func testAliasCollisionsReturnEachConceptOnceInSuppliedOrder() {
        let d = Candidate(id: "D", preferredName: "Shared", aliases: ["shared", " SHARED "],
                          parentID: "H", hasDirectRecord: false)
        let s = Candidate(id: "S", preferredName: "Other", aliases: ["shared", "shared"],
                          parentID: "H", hasDirectRecord: false)
        XCTAssertEqual(Matcher.matches("shared", in: [d, s, d]), [
            Match(conceptID: "D", requestedSide: nil),
            Match(conceptID: "S", requestedSide: nil)
        ])
        XCTAssertEqual(Matcher.matches("left shared", in: [s, d, s]), [
            Match(conceptID: "S", requestedSide: .left),
            Match(conceptID: "D", requestedSide: .left)
        ])
    }
}
