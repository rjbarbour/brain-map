import RealityKit
import XCTest
import simd
@testable import BrainMap

final class ProceduralClipFrameTests: XCTestCase {
    private typealias Vector = SIMD3<Float>
    private typealias Vertex = (point: Vector, normal: Vector)
    private let tolerance: Float = 1e-5

    @MainActor
    private func vertices(in mesh: MeshResource) throws -> [Vertex] {
        var result: [Vertex] = []
        for model in mesh.contents.models {
            for part in model.parts {
                let points = part.positions.elements
                let normals = try XCTUnwrap(part.normals).elements
                XCTAssertEqual(points.count, normals.count)
                for (point, normal) in zip(points, normals) {
                    result.append((point, normal))
                }
            }
        }
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(result.allSatisfy { simd_length($0.point).isFinite && simd_length($0.normal).isFinite })
        return result
    }

    @MainActor
    private func vertices(_ name: String, in root: Entity) throws -> [Vertex] {
        let child = try XCTUnwrap(root.findEntity(named: name) as? ModelEntity)
        return try vertices(in: XCTUnwrap(child.model?.mesh))
    }

    private func assertBounds(_ vertices: [Vertex], min lower: Vector, max upper: Vector,
                              file: StaticString = #filePath, line: UInt = #line) {
        for axis in 0..<3 {
            let values = vertices.map { $0.point[axis] }
            XCTAssertEqual(values.min() ?? .nan, lower[axis], accuracy: tolerance, file: file, line: line)
            XCTAssertEqual(values.max() ?? .nan, upper[axis], accuracy: tolerance, file: file, line: line)
        }
    }

    // Match position and normal together, allowing reordered buffers and split cap rims.
    private func assertVertex(_ vertices: [Vertex], _ point: Vector, _ normal: Vector,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(vertices.contains {
            simd_distance($0.point, point) <= tolerance && simd_distance($0.normal, normal) < 0.001
        }, "Missing vertex \(point) with normal \(normal)", file: file, line: line)
    }

    @MainActor
    func testEveryPreviewMeshUsesBrainRootCoordinates() async throws {
        let root = BrainMapScene.makeBrainEntity()
        XCTAssertEqual(root.name, "BrainRoot")
        XCTAssertEqual(root.children.map(\.name).sorted(),
                       ["Brainstem", "Cerebellum", "LeftHemisphere", "RightHemisphere"])
        for child in root.children {
            let model = try XCTUnwrap(child as? ModelEntity)
            XCTAssertNotNil(model.model?.mesh, child.name)
            for column in 0..<4 {
                XCTAssertEqual(child.transform.matrix[column], matrix_identity_float4x4[column], child.name)
            }
        }
    }

    @MainActor
    func testUncutFoldedMeshesPreserveBrainRootBoundsAndNormals() async throws {
        let root = BrainMapScene.makeBrainEntity()
        // Frozen from the pre-bake grids at 38c2a4c, with the old entity translations
        // applied to points only. Each hemisphere samples both lateral and medial folds.
        let left = try vertices("LeftHemisphere", in: root)
        assertBounds(left, min: [0.02422515, -0.04472643, -0.12283188],
                     max: [0.11880364, 0.10025245, 0.12077068])
        assertVertex(left, [0.10893669, 0.01702695, 0.04630469], [0.800358, -0.371358, 0.470660])
        assertVertex(left, [0.02610367, 0.04773163, 0.02943015], [-0.996417, -0.080394, -0.026280])

        let right = try vertices("RightHemisphere", in: root)
        assertBounds(right, min: [-0.11846289, -0.04422000, -0.12077514],
                     max: [-0.02385148, 0.10179986, 0.12031596])
        assertVertex(right, [-0.09966306, 0.00682298, 0.05670032], [-0.865820, -0.008542, 0.500283])
        assertVertex(right, [-0.02892277, 0.04701416, 0.04266967], [0.993443, 0.105177, 0.044817])

        let cerebellum = try vertices("Cerebellum", in: root)
        let offset: Vector = [0, -0.055, -0.068]
        assertBounds(cerebellum, min: [-0.06295949, -0.08871838, -0.11307267],
                     max: [0.06295949, -0.01984574, -0.02292733])
        assertVertex(cerebellum, offset + [0.04472872, -0.00754139, 0.02625176],
                     [0.628662, -0.242428, 0.738927])
        assertVertex(cerebellum, offset + [-0.02873958, 0.01635850, -0.03573370],
                     [-0.328373, 0.472327, -0.817972])
    }

    @MainActor
    func testUncutBrainstemPreservesCylinderAndRotatesCapNormals() async throws {
        let stem = try vertices("Brainstem", in: BrainMapScene.makeBrainEntity())
        // Replay the former entity transform on this runtime's original primitive.
        let cylinder = try vertices(in: .generateCylinder(height: 0.095, radius: 0.022))
        XCTAssertEqual(stem.count, cylinder.count)
        let rotation = simd_quatf(angle: 0.24, axis: [1, 0, 0])
        let offset: Vector = [0, -0.085, -0.015]
        let expected = cylinder.map { rotation.act($0.point) + offset }
        assertBounds(stem, min: expected.reduce(Vector(repeating: .infinity), simd_min),
                     max: expected.reduce(Vector(repeating: -.infinity), simd_max))
        for vertex in cylinder {
            assertVertex(stem, rotation.act(vertex.point) + offset, rotation.act(vertex.normal))
        }

        // A cap normal is a direction. Check both signs independently of the quaternion.
        let axis: Vector = [0, cos(0.24), sin(0.24)]
        for normal in [axis, -axis] {
            XCTAssertTrue(stem.contains {
                simd_distance($0.normal, normal) < 0.001 &&
                    abs(simd_dot($0.point - offset, normal) - 0.0475) <= tolerance
            })
        }
    }

    // Mirror clipBrain's strict discard comparisons using raw mesh coordinates in metres.
    private func retains(_ point: Vector, _ uniform: SIMD4<Float>) -> Bool {
        for axis in 0..<3 {
            let mode = (Int(uniform.w) >> (2 * axis)) & 3
            if mode == 1 && point[axis] > uniform[axis] { return false }
            if mode == 2 && point[axis] < uniform[axis] { return false }
        }
        return true
    }

    @MainActor
    func testSagittalZeroSeparatesBothHemisphereBuffersAndFlips() async throws {
        let root = BrainMapScene.makeBrainEntity()
        let left = try vertices("LeftHemisphere", in: root)
        let right = try vertices("RightHemisphere", in: root)
        let rightProbe: Vector = [0.001, 0, 0] + [-0.044, 0.025, 0]
        let leftProbe: Vector = [-0.001, 0, 0] + [0.044, 0.025, 0]
        XCTAssertEqual(rightProbe.x, -0.043, accuracy: tolerance)
        XCTAssertEqual(leftProbe.x, 0.043, accuracy: tolerance)
        for flipped in [false, true] {
            var clip = ClipPlaneState()
            clip.sagittal = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: flipped)
            let uniform = clip.shaderUniform
            XCTAssertTrue(retains(.zero, uniform))
            XCTAssertEqual(retains(rightProbe, uniform), flipped)
            XCTAssertEqual(retains(leftProbe, uniform), !flipped)
            XCTAssertTrue(right.allSatisfy { retains($0.point, uniform) == flipped })
            XCTAssertTrue(left.allSatisfy { retains($0.point, uniform) != flipped })
        }
    }

    @MainActor
    func testStemAxialAndCoronalCutsFlipCombineAndReset() async throws {
        let root = BrainMapScene.makeBrainEntity()
        let stem = try vertices("Brainstem", in: root).map(\.point)
        let cerebellum = try vertices("Cerebellum", in: root).map(\.point)
        let centre: Vector = [0, -0.085, -0.015]
        let direction: Vector = [0, cos(0.24), sin(0.24)]
        let bottom = centre - direction * 0.040
        let top = centre + direction * 0.040
        var clip = ClipPlaneState()
        for flipped in [false, true] {
            clip.axial = ClipAxisState(isEnabled: true, positionMm: -65, flipDirection: flipped)
            let axial = clip.shaderUniform
            clip.axial.isEnabled = false
            clip.coronal = ClipAxisState(isEnabled: true, positionMm: -15, flipDirection: flipped)
            let coronal = clip.shaderUniform
            XCTAssertEqual(axial.y, -0.065, accuracy: tolerance)
            XCTAssertEqual(coronal.z, -0.015, accuracy: tolerance)
            let intersection: Vector = [0, axial.y, coronal.z]
            for uniform in [axial, coronal] {
                XCTAssertTrue(retains(intersection, uniform))
                XCTAssertEqual(retains(bottom, uniform), !flipped)
                XCTAssertEqual(retains(top, uniform), flipped)
            }
            XCTAssertTrue(cerebellum.allSatisfy { retains($0, coronal) != flipped })
            clip.axial.isEnabled = true
            let combined = clip.shaderUniform
            XCTAssertTrue(retains(intersection, combined))
            XCTAssertEqual(retains(bottom, combined), !flipped)
            XCTAssertEqual(retains(top, combined), flipped)

            // The two rims span all four regions. Each plane must independently
            // reject points that would survive the other one.
            for above in [false, true] {
                for front in [false, true] {
                    let point = try XCTUnwrap(stem.first {
                        ($0.y > -0.065) == above && ($0.z > -0.015) == front
                    })
                    XCTAssertEqual(retains(point, axial), above == flipped)
                    XCTAssertEqual(retains(point, coronal), front == flipped)
                    XCTAssertEqual(retains(point, combined), above == flipped && front == flipped)
                }
            }
            clip.reset()
            XCTAssertFalse(clip.hasActiveClip)
            XCTAssertTrue((stem + cerebellum).allSatisfy { retains($0, clip.shaderUniform) })
        }
    }
}
