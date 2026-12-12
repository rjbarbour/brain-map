import CryptoKit
import Foundation
import RealityKit
import XCTest
import simd
@testable import BrainMap

// Diagnostic only, for #25 with atlas-surface-v0.1.0. Neither state nor material
// assertions constitute pixel, touch responsiveness or TestFlight evidence.
final class SurfaceAcceptanceTests: XCTestCase {
    private let parts = ["BrainstemShell", "Cerebellum", "LeftHemisphere", "RightHemisphere"]

    private enum ProbeError: Error {
        case ambiguousOrMissingPair
        case wrongResource(String)
        case proceduralFallback
    }

    @MainActor
    private func pinnedScene() async throws -> (Entity, AtlasManifest, [Entity]) {
        let root = try XCTUnwrap(Bundle.main.resourceURL)
        let locations = [root, root.appendingPathComponent("StagedAtlas")]
        var directory: URL?
        for (name, ext, digest) in [
            ("BrainSurface", "usdz", "6eb1cb42ba83ca0ccbc7c4fefe0d9fb209b3cb3904d4f7debc9517fee0b4f934"),
            ("manifest", "json", "946e40aad4d0a28e66c9c45a24d2fade2b1c0ab49d5bf2f9213f78ad7e60c380")
        ] {
            let files = locations.map { $0.appendingPathComponent("\(name).\(ext)") }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            guard files.count == 1, let file = files.first,
                  directory == nil || directory == file.deletingLastPathComponent() else {
                throw ProbeError.ambiguousOrMissingPair
            }
            directory = file.deletingLastPathComponent()
            let selected = try XCTUnwrap(AtlasLoader.locateResource(named: name, withExtension: ext, in: .main))
            let actual = SHA256.hash(data: try Data(contentsOf: selected))
                .map { String(format: "%02x", $0) }.joined()
            print("Host \(name).\(ext) SHA-256 \(actual)")
            guard selected.resolvingSymlinksInPath().path == file.resolvingSymlinksInPath().path,
                  actual == digest else { throw ProbeError.wrongResource(name) }
        }

        let result = await AtlasLoader.load(from: .main)
        guard case let .loaded(scene, manifest) = result else { throw ProbeError.proceduralFallback }
        XCTAssertEqual(result.sourceBadge, "NextBrain CC0 Surface (CC0-1.0)")
        XCTAssertEqual(manifest.structures.map(\.entityName).sorted(), parts)
        var pending = [scene]
        var models = [Entity]()
        while let entity = pending.popLast() {
            if entity.components[ModelComponent.self] != nil { models.append(entity) }
            pending.append(contentsOf: entity.children)
        }
        XCTAssertEqual(models.map(\.name).sorted(), parts)
        return (scene, manifest, models)
    }

    @MainActor
    func testPinnedFourPartHost() async throws {
        let (_, manifest, _) = try await pinnedScene()
        XCTAssertEqual(manifest.totalTriangles, 27_224)
    }

    @MainActor
    func testMaterialBindingAndUniformUpdates() async throws {
        let (root, manifest, models) = try await pinnedScene()
        var clip = ClipPlaneState()
        clip.updateBounds(manifest.boundsMniMm)
        ClipMaterialController.applyClipMaterials(to: root, manifest: manifest, uniform: clip.shaderUniform)
        for step in 0...3 {
            switch step {
            case 1:
                clip.axial = ClipAxisState(isEnabled: true, positionMm: 15)
                clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -10)
            case 2: clip.sagittal.flipDirection = true
            case 3: clip.reset()
            default: break
            }
            if step > 0 { ClipMaterialController.updateUniform(clip.shaderUniform, on: root) }
            for model in models {
                let component = try XCTUnwrap(model.components[ModelComponent.self], model.name)
                XCTAssertEqual(component.materials.count, 1, model.name)
                let material = try XCTUnwrap(component.materials.first as? CustomMaterial, model.name)
                XCTAssertEqual(material.custom.value, clip.shaderUniform, "\(model.name) step \(step)")
            }
        }
    }

    func testClipAxesFlipCombinationAndReset() {
        // Shader modes 1 and 2 keep <= and >= respectively. MNI X is negated,
        // MNI Y becomes model Z and MNI Z becomes model Y.
        var clip = ClipPlaneState()
        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -10)
        XCTAssertEqual(clip.shaderUniform.x, 0.010, accuracy: 1e-6)
        XCTAssertEqual(clip.shaderUniform.w, 2, "left")
        clip.sagittal.flipDirection = true
        XCTAssertEqual(clip.shaderUniform.w, 1, "right")
        clip.reset()
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: -20)
        XCTAssertEqual(clip.shaderUniform.z, -0.020, accuracy: 1e-6)
        XCTAssertEqual(clip.shaderUniform.w, 16, "posterior")
        clip.coronal.flipDirection = true
        XCTAssertEqual(clip.shaderUniform.w, 32, "anterior")
        clip.reset()
        clip.axial = ClipAxisState(isEnabled: true, positionMm: 15)
        XCTAssertEqual(clip.shaderUniform.y, 0.015, accuracy: 1e-6)
        XCTAssertEqual(clip.shaderUniform.w, 4, "inferior")
        clip.axial.flipDirection = true
        XCTAssertEqual(clip.shaderUniform.w, 8, "superior")
        clip.axial.flipDirection = false
        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -10)
        XCTAssertEqual(clip.shaderUniform.w, 6, "inferior and left")
        clip.sagittal.flipDirection = true
        XCTAssertEqual(clip.shaderUniform.w, 5, "inferior and right")
        clip.reset()
        XCTAssertFalse(clip.hasActiveClip)
        XCTAssertFalse(clip.sagittal.flipDirection || clip.coronal.flipDirection || clip.axial.flipDirection)
        XCTAssertEqual(clip.shaderUniform.w, 0)
    }

    func testFrontAndTopDirections() {
        let anterior = AtlasManifest.mniMmToRealityKitMeters([0, 10, 0])
        let superior = AtlasManifest.mniMmToRealityKitMeters([0, 0, 10])
        let front = BrainCameraState(preset: .front).rotation
        XCTAssertEqual(front.act(anterior).z, 0.010, accuracy: 1e-6)
        XCTAssertEqual(front.act(superior).y, 0.010, accuracy: 1e-6)
        let top = BrainCameraState(preset: .top).rotation
        XCTAssertGreaterThan(top.act(superior).z, 0.009)
        XCTAssertLessThan(top.act(anterior).y, -0.009)
    }

    func testAnatomicalLeftDirection() {
        let left = AtlasManifest.mniMmToRealityKitMeters([-10, 0, 0])
        let view = BrainCameraState(preset: .left).rotation
        XCTAssertEqual(view.act(left).z, 0.010, accuracy: 1e-6, "Anatomical left must face the camera")
    }

    func testGestureStateAndCameraReset() {
        var camera = BrainCameraState(preset: .front)
        camera.updateDrag(translationWidth: 50, translationHeight: -25)
        camera.updateMagnification(1.5)
        let rotation = camera.rotation
        camera.commitDrag()
        camera.commitMagnification()
        XCTAssertEqual(camera.effectiveYaw, 0.6, accuracy: 1e-5)
        XCTAssertEqual(camera.effectivePitch, -0.3, accuracy: 1e-5)
        XCTAssertEqual(camera.effectiveScale, 1.5, accuracy: 1e-5)
        XCTAssertEqual(camera.rotation.vector, rotation.vector)
        camera.apply(.reset)
        XCTAssertEqual(camera, BrainCameraState())
    }
}
