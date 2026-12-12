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
