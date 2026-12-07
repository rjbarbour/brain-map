import RealityKit
import XCTest
@testable import BrainMap

final class BrainMapTests: XCTestCase {
    func testHeaderTitleMatchesHelloWorld() {
        XCTAssertEqual(BrainMapHello.headerTitle, "Brain Map — Hello World")
    }

    @MainActor
    func testPlaceholderSphereCreatesModelEntity() {
        let entity = BrainMapHello.makePlaceholderSphere()
        XCTAssertNotNil(entity.model)
    }
}
