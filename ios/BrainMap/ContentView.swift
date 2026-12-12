import RealityKit
import SwiftUI
import UIKit
import simd

enum BrainMapScene {
    static let headerTitle = "Brain Map"
    static let versionLabel = "v0.3.0"

    @MainActor
    static func makeBrainEntity() -> Entity {
        let root = Entity()
        root.name = "BrainRoot"

        var cortexMaterial = PhysicallyBasedMaterial()
        cortexMaterial.baseColor = .init(tint: UIColor(red: 0.90, green: 0.72, blue: 0.70, alpha: 1.0))
        cortexMaterial.roughness = .init(floatLiteral: 0.62)
        cortexMaterial.metallic = .init(floatLiteral: 0.0)

        var cerebellumMaterial = PhysicallyBasedMaterial()
        cerebellumMaterial.baseColor = .init(tint: UIColor(red: 0.78, green: 0.58, blue: 0.57, alpha: 1.0))
        cerebellumMaterial.roughness = .init(floatLiteral: 0.68)
        cerebellumMaterial.metallic = .init(floatLiteral: 0.0)

        var stemMaterial = PhysicallyBasedMaterial()
        stemMaterial.baseColor = .init(tint: UIColor(red: 0.88, green: 0.80, blue: 0.76, alpha: 1.0))
        stemMaterial.roughness = .init(floatLiteral: 0.70)
        stemMaterial.metallic = .init(floatLiteral: 0.0)

        // Left & right cerebral hemispheres with procedural gyri/sulci folds
        let leftHemisphere = ModelEntity(
            mesh: makeHemisphereMesh(side: -1),
            materials: [cortexMaterial]
        )
        leftHemisphere.name = "LeftHemisphere"
        leftHemisphere.position = SIMD3<Float>(-0.044, 0.025, 0.0)
        root.addChild(leftHemisphere)

        let rightHemisphere = ModelEntity(
            mesh: makeHemisphereMesh(side: 1),
            materials: [cortexMaterial]
        )
        rightHemisphere.name = "RightHemisphere"
        rightHemisphere.position = SIMD3<Float>(0.044, 0.025, 0.0)
        root.addChild(rightHemisphere)

        // Cerebellum (posterior inferior, with fine horizontal folia ridges)
        let cerebellum = ModelEntity(
            mesh: makeCerebellumMesh(),
            materials: [cerebellumMaterial]
        )
        cerebellum.name = "Cerebellum"
        cerebellum.position = SIMD3<Float>(0.0, -0.055, -0.068)
        root.addChild(cerebellum)

        // Brainstem (pons + medulla)
        let brainstem = ModelEntity(
            mesh: .generateCylinder(height: 0.095, radius: 0.022),
            materials: [stemMaterial]
        )
        brainstem.name = "Brainstem"
        brainstem.position = SIMD3<Float>(0.0, -0.085, -0.015)
        brainstem.orientation = simd_quatf(angle: 0.24, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(brainstem)

        return root
    }

    @MainActor
    static func makeLightingRig() -> Entity {
        let rig = Entity()

        let keyLight = DirectionalLight()
        keyLight.light.intensity = 2400
        keyLight.light.color = .white
        keyLight.look(at: .zero, from: SIMD3<Float>(0.6, 0.9, 1.0), relativeTo: nil)
        rig.addChild(keyLight)

        let fillLight = DirectionalLight()
        fillLight.light.intensity = 900
        fillLight.light.color = UIColor(red: 0.85, green: 0.90, blue: 1.0, alpha: 1.0)
        fillLight.look(at: .zero, from: SIMD3<Float>(-0.8, -0.4, -0.9), relativeTo: nil)
        rig.addChild(fillLight)

        return rig
    }

    private static func makeHemisphereMesh(side: Float) -> MeshResource {
        // Deformed UV sphere sculpted into an organic cerebral hemisphere with gyri/sulci
        makeDeformedSphereMesh(name: side < 0 ? "LeftHemisphereMesh" : "RightHemisphereMesh", stacks: 40, slices: 48) { unit in
            var p = unit

            // Flatten medial face along the longitudinal fissure
            let isMedial = (side < 0 && p.x > 0) || (side > 0 && p.x < 0)
            if isMedial {
                p.x *= 0.28
            }

            // Elongate front-to-back (Z), slightly taller (Y), narrower side-to-side (X)
            var scaled = SIMD3<Float>(p.x * 0.064, p.y * 0.072, p.z * 0.118)

            // Subtle temporal lobe fullness laterally & inferiorly
            let lateral = max(0, p.x * side)
            let temporalMask = lateral * max(0, -p.y + 0.25) * exp(-pow(p.z - 0.05, 2) * 3.5)
            scaled.x += side * temporalMask * 0.014
            scaled.y -= temporalMask * 0.010

            // Slight upward arch along the inferior base
            if p.y < -0.2 {
                scaled.y += (-p.y - 0.2) * 0.012
            }

            // Procedural gyri/sulci ridges (attenuated on the flat medial wall)
            let foldStrength: Float = isMedial ? 0.0018 : 0.0052
            let f1 = sin(unit.x * 13.0 + sin(unit.z * 9.0) * 1.6) * cos(unit.y * 11.0 + unit.z * 7.0)
            let f2 = sin(unit.z * 17.0 - unit.y * 12.0 + side * 0.9) * 0.5
            let ridge = (f1 + f2) * foldStrength

            return scaled + unit * ridge
        }
    }

    private static func makeCerebellumMesh() -> MeshResource {
        makeDeformedSphereMesh(name: "CerebellumMesh", stacks: 28, slices: 36) { unit in
            // Two-lobed tucked shape with fine horizontal folia ridges
            let notch = 1.0 - 0.16 * exp(-pow(unit.x * 4.5, 2))
            var scaled = SIMD3<Float>(unit.x * 0.062, unit.y * 0.036 * notch, unit.z * 0.044)
            let folia = sin(unit.y * 34.0) * 0.0022
            scaled += unit * folia
            return scaled
        }
    }

    private static func makeDeformedSphereMesh(
        name: String,
        stacks: Int,
        slices: Int,
        deform: (SIMD3<Float>) -> SIMD3<Float>
    ) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity((stacks + 1) * (slices + 1))

        for i in 0...stacks {
            let v = Float(i) / Float(stacks)
            let phi = v * .pi
            let sinPhi = sin(phi)
            let cosPhi = cos(phi)

            for j in 0...slices {
                let u = Float(j) / Float(slices)
                let theta = u * 2.0 * .pi
                let unit = SIMD3<Float>(
                    sinPhi * cos(theta),
                    cosPhi,
                    sinPhi * sin(theta)
                )
                positions.append(deform(unit))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(stacks * slices * 6)
        let stride = slices + 1

        for i in 0..<stacks {
            for j in 0..<slices {
                let a = UInt32(i * stride + j)
                let b = UInt32((i + 1) * stride + j)
                let c = UInt32((i + 1) * stride + j + 1)
                let d = UInt32(i * stride + j + 1)

                indices.append(contentsOf: [a, d, b])
                indices.append(contentsOf: [d, c, b])
            }
        }

        // Smooth per-vertex normals from triangle faces
        var normals = Array(repeating: SIMD3<Float>.zero, count: positions.count)
        for t in Swift.stride(from: 0, to: indices.count, by: 3) {
            let i0 = Int(indices[t])
            let i1 = Int(indices[t + 1])
            let i2 = Int(indices[t + 2])
            let e1 = positions[i1] - positions[i0]
            let e2 = positions[i2] - positions[i0]
            let n = simd_cross(e1, e2)
            normals[i0] += n
            normals[i1] += n
            normals[i2] += n
        }
        for idx in normals.indices {
            let len = simd_length(normals[idx])
            normals[idx] = len > 1e-6 ? (normals[idx] / len) : SIMD3<Float>(0, 1, 0)
        }

        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.primitives = .triangles(indices)

        if let mesh = try? MeshResource.generate(from: [descriptor]) {
            return mesh
        }
        return .generateSphere(radius: 0.08)
    }
}

struct ContentView: View {
    @State private var camera = BrainCameraState()
    @State private var clipState = ClipPlaneState()
    @State private var showSliceDrawer = false
    @State private var stagedAtlasRoot: Entity?
    @State private var atlasBadge: String = "Loading…"

    var body: some View {
        let targetRotation = camera.rotation
        let targetScale = camera.effectiveScale
        let targetClipUniform = clipState.shaderUniform

        ZStack {
            RealityView { content in
                content.camera = .virtual
                let brain = BrainMapScene.makeBrainEntity()
                ClipMaterialController.applyClipMaterials(
                    to: brain,
                    manifest: nil,
                    uniform: targetClipUniform
                )
                brain.position = SIMD3<Float>(0, 0, -0.42)
                brain.transform.rotation = targetRotation
                brain.scale = SIMD3<Float>(repeating: targetScale)
                content.add(brain)
                content.add(BrainMapScene.makeLightingRig())
            } update: { content in
                if let staged = stagedAtlasRoot {
                    let existing = content.entities.first(where: { $0.name == "BrainRoot" })
                    if existing !== staged {
                        existing?.removeFromParent()
                        staged.position = SIMD3<Float>(0, 0, -0.42)
                        content.add(staged)
                    }
                }
                if let brain = content.entities.first(where: { $0.name == "BrainRoot" }) {
                    brain.transform.rotation = targetRotation
                    brain.scale = SIMD3<Float>(repeating: targetScale)
                    ClipMaterialController.updateUniform(targetClipUniform, on: brain)
                }
            }
            .ignoresSafeArea()
            .task {
                let result = await AtlasLoader.load()
                atlasBadge = result.sourceBadge
                if case .loaded(let root, let manifest) = result {
                    clipState.updateBounds(manifest.boundsMniMm)
                    ClipMaterialController.applyClipMaterials(
                        to: root,
                        manifest: manifest,
                        uniform: clipState.shaderUniform
                    )
                    stagedAtlasRoot = root
                }
            }

            // Dedicated transparent gesture layer above RealityView so touches are never swallowed
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            camera.updateDrag(
                                translationWidth: Float(value.translation.width),
                                translationHeight: Float(value.translation.height)
                            )
                        }
                        .onEnded { _ in
                            camera.commitDrag()
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            camera.updateMagnification(Float(value.magnification))
                        }
                        .onEnded { _ in
                            camera.commitMagnification()
                        }
                )
                .onTapGesture(count: 2) {
                    camera.apply(.reset)
                }

            VStack(spacing: 10) {
                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Text(BrainMapScene.headerTitle)
                            .font(.title2.weight(.semibold))
                        Text(BrainMapScene.versionLabel)
                            .font(.caption.monospaced())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    Text(atlasBadge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(String(format: "Drag to spin • Pinch to zoom (%.1f×) • Double-tap to reset", targetScale))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)
                .padding(.horizontal)

                Spacer()

                if showSliceDrawer {
                    ClipControlsView(clipState: $clipState)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(spacing: 6) {
                    ForEach(CameraPreset.allCases) { preset in
                        Button(preset.rawValue) {
                            camera.apply(preset)
                        }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showSliceDrawer.toggle()
                        }
                    } label: {
                        Label("Slice", systemImage: "scissors")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(clipState.hasActiveClip || showSliceDrawer ? .accentColor : .secondary)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 20)
            }
        }
    }
}

#Preview {
    ContentView()
}
