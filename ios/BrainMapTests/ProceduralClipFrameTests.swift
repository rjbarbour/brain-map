import RealityKit
import XCTest
import simd
@testable import BrainMap

final class ProceduralClipFrameTests: XCTestCase {
    @MainActor
    func testEveryPreviewMeshUsesBrainRootCoordinates() async throws {
        let root = BrainMapScene.makeBrainEntity()
        XCTAssertEqual(root.name, "BrainRoot")
        XCTAssertEqual(root.children.map(\.name).sorted(),
                       ["Brainstem", "Cerebellum", "LeftHemisphere", "RightHemisphere"])
        for child in root.children {
            let model = try XCTUnwrap(child as? ModelEntity)
            XCTAssertNotNil(model.model?.mesh, child.name)
            XCTAssertEqual(child.transform.matrix, matrix_identity_float4x4, child.name)
        }
    }
}
