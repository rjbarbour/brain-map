import Foundation
import RealityKit
import XCTest
import simd
@testable import BrainMap

final class ViewportFramingIntegrationTests: XCTestCase {
    private let phone = CGSize(width: 430, height: 380)
    private let tablet = CGSize(width: 782, height: 900)

    @MainActor
    func testSliceViewportAndBoundedPositionExcludePanelTouches() async throws {
        XCTAssertEqual(ViewportGeometry.sliceViewport(in: CGSize(width: 430, height: 700)), phone)
        XCTAssertEqual(ViewportGeometry.sliceViewport(in: CGSize(width: 1210, height: 900)), tablet)
        var position = ViewportPosition()
        XCTAssertEqual(position.fraction, 0)
        position.moveUp()
        XCTAssertEqual(ViewportGeometry(size: phone, position: position).renderCenter.y, 171, accuracy: 0.001)
        for _ in 0..<5 { position.moveUp() }
        XCTAssertFalse(position.canMoveUp)
        XCTAssertTrue(position.canMoveDown)
        let geometry = ViewportGeometry(size: phone, position: position)
        XCTAssertEqual(geometry.renderCenter.y, 95, accuracy: 0.001)
        XCTAssertEqual(ViewportGeometry(size: tablet, position: position).renderCenter.y, 225, accuracy: 0.001)
        XCTAssertNil(geometry.localPoint(CGPoint(x: 150, y: 381)))
        XCTAssertNil(ViewportGeometry(size: tablet, position: position).localPoint(CGPoint(x: 783, y: 200)))
        let local = try XCTUnwrap(geometry.localPoint(geometry.renderCenter))
        XCTAssertEqual(local.x, geometry.renderSize.width / 2, accuracy: 0.001)
        XCTAssertEqual(local.y, geometry.renderSize.height / 2, accuracy: 0.001)
        position.moveDown()
        XCTAssertEqual(position.fraction, -0.20, accuracy: 1e-8)
        for _ in 0..<10 { position.moveDown() }
        XCTAssertFalse(position.canMoveDown)
        XCTAssertEqual(position.fraction, 0.25, accuracy: 1e-8)
        position.moveUp()
        XCTAssertEqual(position.fraction, 0.20, accuracy: 1e-8)
        position.centre()
        XCTAssertEqual(position.fraction, 0)
    }

    @MainActor
    private func makeScene(_ state: inout InspectionState, size: SIMD3<Float> = [0.02, 0.02, 0.02],
                           at location: SIMD3<Float> = [0.025, -0.01, 0]) throws -> AtlasScene {
        let manifest = try AtlasManifest.decode(from: Data("""
        {
          "schemaVersion": "1.0.0",
          "dataset": {"name":"Fixture","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm": {"min":[-120,-120,-120],"max":[120,120,120]},
          "totalTriangles": 12,
          "structures": [
            {"id":"target","entityName":"Box","displayName":"Box","tier":"cortex","hemisphere":"left","triangleCount":12,"colorHex":"#DDDDDD","license":"CC0-1.0"}
          ]
        }
        """.utf8))
        let root = Entity()
        let node = ModelEntity(mesh: .generateBox(size: size), materials: [SimpleMaterial()])
        node.name = "Box"
        node.position = location
        root.addChild(node)
        return state.load(.loaded(root: root, manifest: manifest))
    }

    @MainActor
    func testSlicePreservesIsolatedPoseAndReturnsToSavedPlacementWithCurrentCuts() async throws {
        var state = InspectionState()
        let scene = try makeScene(&state)
        let record = try XCTUnwrap(scene.manifest?.structures.first)
        state.camera.apply(.left)
        state.camera.scale = 1.25
        state.position.moveDown()
        state.select(record, in: scene)
        let context = state.camera
        state.setIsolation(true, in: scene)
        state.camera.apply(.top)
        state.camera.scale = 1.4
        state.position.centre()
        state.position.moveUp()
        let isolatedCamera = state.camera
        for _ in 0..<2 {
            state.togglePanel(.slice)
            XCTAssertEqual(state.panel, .slice)
            XCTAssertEqual(state.selection, record)
            XCTAssertTrue(state.isolated)
            state.clip.sagittal.isEnabled = true
            state.clip.axial = ClipAxisState(isEnabled: true, positionMm: 13)
            state.togglePanel(.slice)
            XCTAssertNil(state.panel)
            XCTAssertEqual(state.selection, record)
            XCTAssertTrue(state.isolated)
            XCTAssertEqual(state.camera, isolatedCamera)
            XCTAssertEqual(state.position.fraction, -0.05, accuracy: 1e-8)
        }
        let cuts = state.clip
        state.position.centre()
        XCTAssertEqual(state.camera, isolatedCamera)
        XCTAssertEqual(state.clip, cuts)
        state.setIsolation(false, in: scene)
        XCTAssertEqual(state.camera, context)
        XCTAssertEqual(state.clip, cuts)
        XCTAssertEqual(state.selection, record)
        XCTAssertEqual(state.position.fraction, 0.05, accuracy: 1e-8)
        state.reset()
        XCTAssertEqual(state.position.fraction, 0)
        XCTAssertNil(state.selection)
        XCTAssertFalse(state.clip.hasActiveClip)
        XCTAssertEqual(state.camera, BrainCameraState())
    }

    private func baselineFocalLength(_ size: CGSize) -> CGFloat {
        min(size.width, size.height) / (2 * tan(11 * CGFloat.pi / 180))
    }

    @MainActor
    private func render(_ scene: AtlasScene, _ state: InspectionState, in size: CGSize) -> CGFloat {
        scene.update(camera: state.camera, clip: state.clip, layers: state.layers,
                     selected: state.selection, isolated: state.isolated, viewport: size)
        guard case .horizontal = scene.lens.camera.fieldOfViewOrientation else {
            XCTFail("Render width must control horizontal projection")
            return 0
        }
        let halfAngle = CGFloat(scene.lens.camera.fieldOfViewInDegrees) * .pi / 360
        return size.width / (2 * tan(halfAngle))
    }

    @MainActor
    func testProjectedEdgesUseOriginalUncutReferenceAndSingleMargin() async throws {
        // Invert the 22° pinhole projection at the front face, 59 cm from the lens.
        // Each box straddles both axes, so its front face supplies all four extrema.
        let cases: [(CGSize, CGRect, CGFloat)] = [
            (phone, CGRect(x: -100, y: -90, width: 200, height: 200), 1.5),
            (phone, CGRect(x: -100, y: -90, width: 200, height: 240), 178 / 150),
            (tablet, CGRect(x: -304, y: -200, width: 514, height: 400), 379 / 304)
        ]
        for (size, reference, expected) in cases {
            let focal = baselineFocalLength(size)
            let metresPerPoint = 0.59 / focal
            let extent = SIMD3<Float>(Float(reference.width * metresPerPoint),
                                      Float(reference.height * metresPerPoint), 0.02)
            let centre = SIMD3<Float>(Float(reference.midX * metresPerPoint),
                                      Float(-reference.midY * metresPerPoint), 0)
            var state = InspectionState()
            let scene = try makeScene(&state, size: extent, at: centre)
            state.camera.apply(.front)
            let tight = CGSize(width: 230, height: 160)
            for viewport in [size, tight, size] {
                let applied = render(scene, state, in: viewport)
                let bounds = scene.root.visualBounds(relativeTo: nil)
                let pointsPerMetre = applied / CGFloat(scene.lens.position.z - bounds.max.z)
                let projection = CGRect(x: CGFloat(bounds.min.x) * pointsPerMetre + viewport.width / 2,
                                        y: -CGFloat(bounds.max.y) * pointsPerMetre + viewport.height / 2,
                                        width: CGFloat(bounds.extents.x) * pointsPerMetre,
                                        height: CGFloat(bounds.extents.y) * pointsPerMetre)
                XCTAssertGreaterThanOrEqual(projection.minX, 11)
                XCTAssertGreaterThanOrEqual(projection.minY, 11)
                XCTAssertLessThanOrEqual(projection.maxX, viewport.width - 11)
                XCTAssertLessThanOrEqual(projection.maxY, viewport.height - 11)
                if viewport == size {
                    XCTAssertEqual(applied / focal, expected, accuracy: 1e-5)
                    XCTAssertEqual(projection.minX, size.width / 2 + reference.minX * expected, accuracy: 1)
                    XCTAssertEqual(projection.maxX, size.width / 2 + reference.maxX * expected, accuracy: 1)
                    XCTAssertEqual(projection.minY, size.height / 2 + reference.minY * expected, accuracy: 1)
                    XCTAssertEqual(projection.maxY, size.height / 2 + reference.maxY * expected, accuracy: 1)
                }
                state.clip.axial = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: true)
                XCTAssertEqual(render(scene, state, in: viewport), applied, accuracy: 0.001)
                state.clip.reset()
                XCTAssertEqual(state.camera.effectiveScale, 1)
            }
        }
    }

    @MainActor
    func testLaunchResetAndZoomedInferiorLandmark() async throws {
        var state = InspectionState()
        let scene = try makeScene(&state, at: [0, -0.045, 0])
        let initial = render(scene, state, in: phone)
        XCTAssertEqual(initial / baselineFocalLength(phone), 1.5, accuracy: 1e-5)
        state.camera.apply(.front)
        state.camera.updateMagnification(2)
        state.camera.commitMagnification()
        let focal = render(scene, state, in: phone)
        let bounds = scene.root.visualBounds(relativeTo: nil)
        let y = -CGFloat(bounds.min.y) * focal / CGFloat(scene.lens.position.z - bounds.max.z)
        XCTAssertGreaterThan(phone.height / 2 + y, phone.height)
        for _ in 0..<5 { state.position.moveUp() }
        let geometry = ViewportGeometry(size: phone, position: state.position)
        XCTAssertLessThan(geometry.renderCenter.y + y, phone.height)
        let local = try XCTUnwrap(geometry.localPoint(CGPoint(x: 215, y: geometry.renderCenter.y + y)))
        XCTAssertEqual(local.y, geometry.renderSize.height / 2 + y, accuracy: 0.001)
        XCTAssertEqual(scene.root.position, .zero)
        state.reset()
        XCTAssertEqual(render(scene, state, in: phone), initial, accuracy: 0.001)
        XCTAssertEqual(state.position.fraction, 0)
    }

    @MainActor
    func testOffCentreRayTracksSelectionAcrossSliceRotationAndCompleteCut() async throws {
        var state = InspectionState()
        let scene = try makeScene(&state)
        let record = try XCTUnwrap(scene.manifest?.structures.first)
        let node = try XCTUnwrap(scene.nodes[record.entityName])
        state.camera.apply(.front)
        state.camera.scale = 1.25
        state.position.moveUp()
        state.select(record, in: scene)
        state.clip.axial = ClipAxisState(isEnabled: true, positionMm: 15)
        state.clip.coronal = ClipAxisState(isEnabled: true, positionMm: 15)
        let cuts = state.clip

        for isolated in [false, true] {
            state.setIsolation(isolated, in: scene)
            state.camera.scale = 1.25
            let camera = state.camera
            let fraction = state.position.fraction
            for _ in 0..<2 {
                state.togglePanel(.slice)
                for size in [phone, tablet, phone] {
                    let focal = render(scene, state, in: size)
                    let geometry = ViewportGeometry(size: size, position: state.position)
                    let centre = node.convert(position: .zero, to: nil)
                    let lens = scene.lens.position
                    if isolated {
                        XCTAssertEqual(focal, baselineFocalLength(size), accuracy: 0.001)
                        XCTAssertLessThan(simd_length(centre), 1e-5)
                        XCTAssertEqual(node.visualBounds(relativeTo: nil).extents.max(), 0.175, accuracy: 1e-5)
                    } else {
                        XCTAssertEqual(centre.x, 0.025 * 1.25, accuracy: 1e-5)
                        XCTAssertEqual(centre.y, -0.01 * 1.25, accuracy: 1e-5)
                    }
                    let scale = focal / CGFloat(lens.z - centre.z)
                    let tap = CGPoint(x: size.width / 2 + CGFloat(centre.x) * scale,
                                      y: size.height * (0.5 + CGFloat(fraction)) - CGFloat(centre.y) * scale)
                    let local = try XCTUnwrap(geometry.localPoint(tap))
                    let ray = SIMD3<Float>(Float((local.x - geometry.renderSize.width / 2) / focal),
                                           Float((geometry.renderSize.height / 2 - local.y) / focal), -1)
                    XCTAssertEqual(scene.pick(origin: lens, direction: ray), record)
                    state.clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -110)
                    XCTAssertEqual(render(scene, state, in: size), focal, accuracy: 0.001)
                    XCTAssertEqual(scene.pick(origin: lens, direction: ray), scene.canClip ? nil : record)
                    XCTAssertEqual(state.selection, record)
                    state.clip.sagittal.flipDirection = true
                    XCTAssertEqual(render(scene, state, in: size), focal, accuracy: 0.001)
                    XCTAssertEqual(scene.pick(origin: lens, direction: ray), record)
                    state.clip = cuts
                }
                state.togglePanel(.slice)
                XCTAssertNil(state.panel)
                XCTAssertEqual(state.selection, record)
                XCTAssertEqual(state.isolated, isolated)
                XCTAssertEqual(state.camera, camera)
                XCTAssertEqual(state.position.fraction, fraction, accuracy: 1e-8)
                XCTAssertEqual(state.clip, cuts)
            }
        }
        state.clearSelection()
        XCTAssertNil(state.selection)
        XCTAssertFalse(state.isolated)
    }
}
