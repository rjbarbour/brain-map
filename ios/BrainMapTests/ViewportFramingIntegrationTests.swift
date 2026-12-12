import Foundation
import RealityKit
import XCTest
import simd
@testable import BrainMap

final class ViewportFramingIntegrationTests: XCTestCase {
    private let phone = CGSize(width: 430, height: 380)
    private let tablet = CGSize(width: 782, height: 900)

    func testSliceViewportAndBoundedPositionExcludePanelTouches() throws {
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
}
