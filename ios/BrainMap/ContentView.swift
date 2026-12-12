import RealityKit
import SwiftUI
import simd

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
