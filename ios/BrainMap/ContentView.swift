import RealityKit
import SwiftUI
import simd

struct ContentView: View {
    @State private var camera = BrainCameraState()
    @State private var clipState = ClipPlaneState()
    @State private var showSliceDrawer = false
    @State private var scene: AtlasScene?
    @State private var layers = AtlasLayers()

    var body: some View {
        ZStack {
            if let scene {
                GeometryReader { proxy in
                    RealityView { content in
                        content.camera = .virtual
                        content.add(scene.lens)
                        content.add(scene.root)
                        content.add(BrainMapScene.makeLightingRig())
                    } update: { _ in
                        scene.lens.camera.fieldOfViewOrientation =
                            proxy.size.width < proxy.size.height ? .horizontal : .vertical
                        scene.update(camera: camera, clip: clipState, layers: layers)
                    }
                }
                .ignoresSafeArea()
            } else {
                ProgressView("Loading atlas…")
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
                    Text(scene?.sourceBadge ?? "")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(String(format: "Drag to spin • Pinch to zoom (%.1f×) • Double-tap to reset", camera.effectiveScale))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)
                .padding(.horizontal)

                Spacer()

                if scene?.manifest?.hasInterior == true {
                    Button {
                        layers.toggleExterior()
                    } label: {
                        Label(layers.exteriorHidden ? "Show exterior" : "Hide exterior",
                              systemImage: layers.exteriorHidden ? "eye" : "eye.slash")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("Toggles the cerebral hemispheres, cerebellum and brainstem shell")
                }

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
        .task {
            guard scene == nil else { return }
            let result = await AtlasLoader.load()
            guard !Task.isCancelled else { return }
            if case let .loaded(_, manifest) = result {
                clipState.updateBounds(manifest.boundsMniMm)
            }
            scene = AtlasScene(result: result, clip: clipState)
        }
    }
}

#Preview {
    ContentView()
}
