import RealityKit
import XCTest
@testable import BrainMap

final class BrainMapTests: XCTestCase {
    func testVersionLabelMatchesRelease() {
        XCTAssertEqual(BrainMapScene.headerTitle, "Brain Map")
        XCTAssertEqual(BrainMapScene.versionLabel, "v0.2.1")
    }

    @MainActor
    func testBrainEntityContainsCoreParts() {
        let brain = BrainMapScene.makeBrainEntity()
        let childNames = Set(brain.children.map(\.name))
        XCTAssertTrue(childNames.contains("LeftHemisphere"))
        XCTAssertTrue(childNames.contains("RightHemisphere"))
        XCTAssertTrue(childNames.contains("Cerebellum"))
        XCTAssertTrue(childNames.contains("Brainstem"))
    }
}
