import Foundation
import RealityKit
import UIKit
import XCTest
@testable import BrainMap

final class SurroundingsTests: XCTestCase {
    private let viewport = CGSize(width: 430, height: 380)

    @MainActor
    private func fixture(_ state: inout InspectionState) throws -> AtlasScene {
        let manifest = try AtlasManifest.decode(from: Data("""
        {
          "schemaVersion":"1.0.0",
          "dataset":{"name":"Fixture","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm":{"min":[-100,-100,-100],"max":[100,100,100]},
          "totalTriangles":48,
          "structures":[
            {"id":"hip-L","entityName":"LeftHippocampus","displayName":"Hippocampus","tier":"deep_forebrain","hemisphere":"left","triangleCount":12,"colorHex":"#6EBC93","license":"CC0-1.0"},
            {"id":"hip-R","entityName":"RightHippocampus","displayName":"Hippocampus","tier":"deep_forebrain","hemisphere":"right","triangleCount":12,"colorHex":"#6EBC93","license":"CC0-1.0"},
            {"id":"outer","entityName":"Shell","displayName":"Shell","tier":"cortex","hemisphere":"left","triangleCount":12,"colorHex":"#DDDDDD","license":"CC0-1.0"},
            {"id":"hidden","entityName":"Hidden","displayName":"Hidden","tier":"cerebellum","hemisphere":"midline","triangleCount":12,"colorHex":"#EEEEEE","license":"CC0-1.0"}
          ]
        }
        """.utf8))
        let root = Entity()
        let positions: [SIMD3<Float>] = [[0.02, 0, 0], [-0.02, 0, 0], [0.02, 0, 0.04], [0.02, 0, 0.08]]
        for (record, position) in zip(manifest.structures, positions) {
            let box = ModelEntity(mesh: .generateBox(size: 0.02), materials: [PhysicallyBasedMaterial()])
            box.name = record.entityName
            box.position = position
            root.addChild(box)
        }
        let scene = state.load(.loaded(root: root, manifest: manifest))
        state.camera.apply(.front)
        state.layers.setOpacity(0.5, for: "deep_forebrain")
        state.layers.setOpacity(0, for: "cerebellum")
        return scene
    }

    @MainActor
    private func render(_ state: InspectionState, in scene: AtlasScene) {
        scene.update(camera: state.camera, clip: state.clip, layers: state.layers,
                     selected: state.selection, viewport: viewport, surroundings: state.surroundings)
    }

    @MainActor
    private func assertOpacity(_ scene: AtlasScene, _ expected: [Float], line: UInt = #line) throws {
        let records = try XCTUnwrap(scene.manifest?.structures)
        XCTAssertEqual(records.count, expected.count, line: line)
        for (record, alpha) in zip(records, expected) {
            let node = try XCTUnwrap(scene.nodes[record.entityName])
            XCTAssertEqual(scene.effectiveOpacity(for: record), alpha, accuracy: 1e-5, record.id, line: line)
            XCTAssertEqual(node.isEnabled, alpha > 0, record.id, line: line)
            let rendered: Float = node.isEnabled ? (node.components[OpacityComponent.self]?.opacity ?? 1) : 0
            XCTAssertEqual(rendered, alpha, accuracy: 1e-5, record.id, line: line)
        }
    }

    @MainActor
    private func tint(_ node: Entity) throws -> UIColor {
        let material = try XCTUnwrap(node.components[ModelComponent.self]?.materials.first)
        if let custom = material as? CustomMaterial { return custom.baseColor.tint }
        return try XCTUnwrap(material as? PhysicallyBasedMaterial).baseColor.tint
    }

    @MainActor
    func testSameTierTargetsSwapWithoutCompoundingLayerOpacity() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let records = try XCTUnwrap(scene.manifest?.structures)
        let layers = state.layers
        let left = try XCTUnwrap(scene.nodes["LeftHippocampus"])
        let right = try XCTUnwrap(scene.nodes["RightHippocampus"])
        let original = try tint(left)
        state.select(records[0], in: scene)
        XCTAssertEqual(state.surroundings, 1)
        render(state, in: scene)
        try assertOpacity(scene, [1, 0.5, 1, 0])
        let highlight = try tint(left)
        XCTAssertNotEqual(highlight, original)
        state.surroundings = 0.2
        render(state, in: scene)
        try assertOpacity(scene, [1, 0.1, 0.2, 0])
        let peer = try XCTUnwrap(scene.pick(origin: [-0.018, 0, 0.3], direction: [0, 0, -1]))
        XCTAssertEqual(peer.id, "hip-R")
        state.select(peer, in: scene)
        XCTAssertEqual(state.surroundings, 0.2)
        render(state, in: scene)
        try assertOpacity(scene, [0.1, 1, 0.2, 0])
        XCTAssertEqual(try tint(left), original)
        XCTAssertEqual(try tint(right), highlight)
        state.select(records[0], in: scene)
        render(state, in: scene)
        try assertOpacity(scene, [1, 0.1, 0.2, 0])
        XCTAssertEqual(state.layers, layers)
    }

    @MainActor
    func testPickerAndSurfaceEvidenceRespectGhostsZeroAndCuts() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let target = try XCTUnwrap(scene.manifest?.structures.first)
        state.select(target, in: scene)
        let origin = SIMD3<Float>(0.022, 0, 0.3)
        let ray = SIMD3<Float>(0, 0, -1)

        @MainActor
        func check(front: String?, picked: String?, distance: Float?, line: UInt = #line) throws {
            render(state, in: scene)
            let evidence = scene.surfaceEvidence(origin: origin, direction: ray)
            XCTAssertEqual(evidence?.frontmost.id, front, line: line)
            XCTAssertEqual(evidence?.picked.id, picked, line: line)
            XCTAssertEqual(scene.pick(origin: origin, direction: ray)?.id, picked, line: line)
            if let distance {
                XCTAssertEqual(try XCTUnwrap(evidence?.t), distance, accuracy: 1e-5, line: line)
            }
        }
        try check(front: "outer", picked: "outer", distance: 0.25)
        state.surroundings = 0.2
        try check(front: "outer", picked: "hip-L", distance: 0.25)
        let peer = try XCTUnwrap(scene.nodes["RightHippocampus"])
        let originalPosition = peer.position
        peer.position = [0.02, 0, 0.07]
        try check(front: "hip-R", picked: "hip-L", distance: 0.22)
        state.surroundings = 0
        try check(front: "hip-L", picked: "hip-L", distance: 0.29)
        state.surroundings = 0.2
        try check(front: "hip-R", picked: "hip-L", distance: 0.22)
        peer.position = originalPosition
        state.surroundings = 0
        try check(front: "hip-L", picked: "hip-L", distance: 0.29)
        let peerOrigin = SIMD3<Float>(-0.018, 0, 0.3)
        XCTAssertNil(scene.pick(origin: peerOrigin, direction: ray))
        XCTAssertNil(scene.surfaceEvidence(origin: peerOrigin, direction: ray))
        state.clip.coronal = ClipAxisState(isEnabled: true, positionMm: 0)
        try check(front: "hip-L", picked: "hip-L", distance: scene.canClip ? 0.31 : 0.29)
        state.clip.coronal.positionMm = -15
        if scene.canClip {
            try check(front: nil, picked: nil, distance: nil)
            state.surroundings = 0.2
            try check(front: nil, picked: nil, distance: nil)
        } else {
            try check(front: "hip-L", picked: "hip-L", distance: 0.29)
        }
        state.clip.reset()
        state.surroundings = 0
        state.layers.setOpacity(0, for: target.tier)
        try check(front: nil, picked: nil, distance: nil)
        XCTAssertEqual(scene.effectiveOpacity(for: target), 0)
        XCTAssertFalse(try XCTUnwrap(scene.nodes[target.entityName]).isEnabled)
    }

    @MainActor
    private func projectedLandmark(_ node: Entity, scene: AtlasScene, position: ViewportPosition) -> CGRect {
        let centre = ViewportGeometry(size: viewport, position: position).renderCenter
        let angle = CGFloat(scene.lens.camera.fieldOfViewInDegrees) * .pi / 360
        let focal = viewport.width / (2 * tan(angle))
        var rect = CGRect.null
        for x: Float in [-0.01, 0.01] {
            for y: Float in [-0.01, 0.01] {
                for z: Float in [-0.01, 0.01] {
                    let point = node.convert(position: [x, y, z], to: nil) - scene.lens.position
                    let scale = focal / CGFloat(-point.z)
                    let origin = CGPoint(x: centre.x + CGFloat(point.x) * scale,
                                         y: centre.y - CGFloat(point.y) * scale)
                    rect = rect.union(CGRect(origin: origin, size: .zero))
                }
            }
        }
        return rect
    }

    @MainActor
    func testFadeSweepKeepsProjectedLandmarkAndUserPose() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let target = try XCTUnwrap(scene.manifest?.structures.first)
        let node = try XCTUnwrap(scene.nodes[target.entityName])
        state.camera.updateDrag(translationWidth: 26, translationHeight: -14)
        state.camera.commitDrag()
        state.camera.updateMagnification(1.4)
        state.camera.commitMagnification()
        state.position.moveUp()
        state.clip.axial = ClipAxisState(isEnabled: true, positionMm: 5)
        render(state, in: scene)
        let before = projectedLandmark(node, scene: scene, position: state.position)
        XCTAssertGreaterThan(before.width, 0)
        XCTAssertGreaterThan(before.height, 0)
        let original = state
        state.select(target, in: scene)
        for value: Float in [1, 0.2, 0, 1] {
            state.surroundings = value
            render(state, in: scene)
            let actual = projectedLandmark(node, scene: scene, position: state.position)
            XCTAssertEqual(actual.midX, before.midX, accuracy: 1)
            XCTAssertEqual(actual.midY, before.midY, accuracy: 1)
            XCTAssertEqual(actual.width, before.width, accuracy: 1)
            XCTAssertEqual(actual.height, before.height, accuracy: 1)
            XCTAssertEqual(scene.root.position, .zero)
            XCTAssertEqual(state.camera, original.camera)
            XCTAssertEqual(state.position, original.position)
            XCTAssertEqual(state.clip, original.clip)
            XCTAssertEqual(state.layers, original.layers)
            XCTAssertEqual(state.selection, target)
            try assertOpacity(scene, [1, 0.5 * value, value, 0])
            if scene.canClip {
                let material = try XCTUnwrap(node.components[ModelComponent.self]?.materials.first as? CustomMaterial)
                XCTAssertEqual(material.custom.value, original.clip.shaderUniform)
            }
        }
        state.surroundings = 0
        render(state, in: scene)
        state.camera.apply(.top)
        state.camera.scale = 1.75
        state.position.moveDown()
        let changed = state
        state.surroundings = 1
        render(state, in: scene)
        XCTAssertEqual(state.camera, changed.camera)
        XCTAssertEqual(state.position, changed.position)
        XCTAssertEqual(scene.root.scale.x, 1.75, accuracy: 1e-5)
        state.clearSelection()
        render(state, in: scene)
        XCTAssertEqual(state.camera, changed.camera)
        XCTAssertEqual(state.position, changed.position)
        try assertOpacity(scene, [0.5, 0.5, 1, 0])
    }

    @MainActor
    func testSliceRetainsFadeAndSearchRevealSurvivesDismissal() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let target = try XCTUnwrap(scene.manifest?.structures.first { $0.matches("hippocampus left") })
        state.layers.setOpacity(0, for: target.tier)
        state.camera.apply(.left)
        state.position.moveDown()
        state.clip.coronal.isEnabled = true
        state.select(target, in: scene, reveal: true)
        XCTAssertEqual(state.camera, BrainCameraState())
        XCTAssertEqual(state.position.fraction, 0)
        XCTAssertFalse(state.clip.hasActiveClip)
        XCTAssertEqual(state.surroundings, 1)
        render(state, in: scene)
        try assertOpacity(scene, [1, 1, 0.14, 0])
        let revealed = state.layers
        state.surroundings = 0.2
        state.camera.apply(.front)
        state.togglePanel(.slice)
        XCTAssertEqual(state.panel, .slice)
        let session = try XCTUnwrap(state.sliceSession)
        XCTAssertTrue(state.advanceSlice(positionMm: 5, session: session))
        let cut = state.clip
        for _ in 0..<2 {
            state.togglePanel(.slice)
            XCTAssertNil(state.panel)
            XCTAssertEqual(state.selection, target)
            XCTAssertEqual(state.surroundings, 0.2)
            render(state, in: scene)
            try assertOpacity(scene, [1, 0.2, 0.028, 0])
            state.togglePanel(.slice)
            XCTAssertEqual(state.clip, cut)
            XCTAssertEqual(state.layers, revealed)
            XCTAssertEqual(state.surroundings, 0.2)
        }
        state.togglePanel(.slice)
        state.select(nil, in: scene)
        XCTAssertEqual(state.surroundings, 1)
        XCTAssertEqual(state.layers, revealed)
        XCTAssertEqual(state.clip, cut)
        render(state, in: scene)
        try assertOpacity(scene, [1, 1, 0.14, 0])
    }

    @MainActor
    func testSliceResetKeepsOrbitPositionAndFade() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let target = try XCTUnwrap(scene.manifest?.structures.first)
        state.select(target, in: scene)
        state.surroundings = 0.2
        render(state, in: scene)
        state.camera.updateDrag(translationWidth: 10, translationHeight: -8)
        state.camera.commitDrag()
        state.position.moveUp()
        let moved = state
        state.togglePanel(.slice)
        XCTAssertNotNil(state.sliceEntry.proposal)
        XCTAssertFalse(state.clip.hasActiveClip)
        let session = try XCTUnwrap(state.sliceSession)
        XCTAssertTrue(state.advanceSlice(positionMm: 5, session: session))
        XCTAssertTrue(state.clip.hasActiveClip)
        render(state, in: scene)
        state.resetSlices()
        render(state, in: scene)
        XCTAssertFalse(state.clip.hasActiveClip)
        XCTAssertEqual(state.camera, moved.camera)
        XCTAssertEqual(state.position, moved.position)
        XCTAssertEqual(state.selection, target)
        XCTAssertEqual(state.layers, moved.layers)
        XCTAssertEqual(state.surroundings, 0.2)
        try assertOpacity(scene, [1, 0.1, 0.2, 0])
    }

    @MainActor
    func testClearingSelectionResetAndReplacementDiscardTemporaryFade() async throws {
        var state = InspectionState()
        let scene = try fixture(&state)
        let target = try XCTUnwrap(scene.manifest?.structures.first)
        let original = state.layers
        state.select(target, in: scene)
        state.surroundings = 0
        render(state, in: scene)
        state.clearSelection()
        XCTAssertEqual(state.surroundings, 1)
        XCTAssertEqual(state.layers, original)
        render(state, in: scene)
        try assertOpacity(scene, [0.5, 0.5, 1, 0])
        state.select(target, in: scene)
        state.surroundings = 0.2
        state.togglePanel(.layers)
        XCTAssertNil(state.selection)
        XCTAssertEqual(state.surroundings, 1)
        state.select(target, in: scene)
        state.surroundings = 0
        render(state, in: scene)
        state.reset()
        XCTAssertNil(state.selection)
        XCTAssertEqual(state.surroundings, 1)
        XCTAssertEqual(state.layers, AtlasLayers())
        render(state, in: scene)
        try assertOpacity(scene, [1, 1, 1, 1])
        state.select(target, in: scene)
        state.surroundings = 0
        let replacement = try fixture(&state)
        XCTAssertNil(state.selection)
        XCTAssertEqual(state.surroundings, 1)
        render(state, in: replacement)
        try assertOpacity(replacement, [0.5, 0.5, 1, 0])
    }
}
