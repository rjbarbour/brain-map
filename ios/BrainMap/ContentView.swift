import RealityKit
import SwiftUI

/// Keep the gesture surface fixed. Extra render space on the displaced side
/// lets a zoomed landmark scroll back into view without changing the orbit pivot.
struct ViewportGeometry: Equatable {
    let size: CGSize
    private let shift: CGFloat

    init(size: CGSize, position: ViewportPosition) {
        self.size = size
        shift = size.height * CGFloat(position.fraction)
    }

    var renderSize: CGSize {
        CGSize(width: size.width, height: size.height + 2 * abs(shift))
    }

    var renderCenter: CGPoint {
        CGPoint(x: size.width / 2, y: size.height / 2 + shift)
    }

    func localPoint(_ point: CGPoint) -> CGPoint? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        return CGPoint(x: point.x, y: point.y + abs(shift) - shift)
    }

    func workspacePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: point.y - abs(shift) + shift)
    }

    static let drawerInset: CGFloat = 14

    static func isWide(_ size: CGSize) -> Bool {
        size.width >= 600 && size.width > size.height
    }

    static func sideWidth(in workspace: CGSize) -> CGFloat {
        min(400, workspace.width * 0.45)
    }

    static func sliceViewport(in workspace: CGSize) -> CGSize {
        if isWide(workspace) {
            let side = sideWidth(in: workspace) + 2 * drawerInset
            return CGSize(width: workspace.width - side, height: workspace.height)
        }
        let bottom = min(320, workspace.height * 0.5)
        return CGSize(width: workspace.width, height: workspace.height - bottom)
    }
}

/// The inspector and the rendered highlight share one record from the current catalogue.
@MainActor
struct InspectionState {
    enum Panel { case layers, slice }

    var camera = BrainCameraState()
    var clip = ClipPlaneState()
    var layers = AtlasLayers()
    private(set) var selection: AtlasStructureRecord?
    var surroundings: Float = 1
    private(set) var panel: Panel?
    private(set) var sliceEntry = SliceEntryState()
    private(set) var sliceSession: UUID?
    var position = ViewportPosition()
    private var context: (camera: BrainCameraState, position: ViewportPosition)?
    var isolated: Bool { context != nil }

    mutating func load(_ result: AtlasLoadResult) -> AtlasScene {
        self = InspectionState()
        if case let .loaded(_, manifest) = result {
            clip.updateBounds(manifest.boundsMniMm)
        }
        return AtlasScene(result: result, clip: clip)
    }

    mutating func select(_ record: AtlasStructureRecord?, in scene: AtlasScene, reveal: Bool = false) {
        guard let record,
              let current = scene.manifest?.structures.first(where: { $0.id == record.id }),
              scene.nodes[current.entityName] != nil else {
            clearSelection()
            return
        }
        // A second hit on the isolated target keeps its current framing.
        if reveal || selection?.id != current.id {
            restoreContext()
        }
        closePanel()
        selection = current
        if reveal {
            layers.reveal(current)
            clip.reset()
            position.centre()
            camera.apply(.reset)
        }
    }

    mutating func setIsolation(_ enabled: Bool, in scene: AtlasScene) {
        guard enabled else {
            restoreContext()
            return
        }
        guard !isolated, let selection, scene.canIsolate(selection, camera: camera) else { return }
        context = (camera, position)
        position.centre()
        camera.scale = 1
        camera.magnifyScale = 1
    }

    private mutating func restoreContext() {
        guard let context else { return }
        camera = context.camera
        position = context.position
        self.context = nil
    }

    mutating func clearSelection() {
        restoreContext()
        selection = nil
        surroundings = 1
    }

    private mutating func closePanel() {
        sliceEntry.dismiss()
        sliceSession = nil
        panel = nil
    }

    mutating func togglePanel(_ next: Panel) {
        let closing = panel == next
        closePanel()
        guard !closing else { return }
        switch next {
        case .layers:
            clearSelection()
        case .slice:
            // Capture the displayed pose, including an isolated subject's orbit.
            sliceEntry.open(camera: camera, clip: clip)
            sliceSession = UUID()
        }
        panel = next
    }

    var canResetSlices: Bool {
        var reset = clip
        reset.reset()
        return sliceEntry.proposal != nil || clip != reset
    }

    @discardableResult
    mutating func advanceSlice(positionMm: Float, session: UUID) -> Bool {
        guard sliceSession == session else { return false }
        return sliceEntry.commit(positionMm: positionMm, into: &clip)
    }

    mutating func overrideSlices(_ value: ClipPlaneState) {
        // A delayed preview drag must not overwrite a manual axis or reset.
        if sliceEntry.proposal != nil {
            sliceEntry.dismiss()
            sliceSession = UUID()
        }
        clip = value
    }

    mutating func resetSlices() {
        guard canResetSlices else { return }
        sliceEntry.dismiss()
        if panel == .slice { sliceSession = UUID() }
        clip.reset()
    }

    mutating func toggleExterior() {
        clearSelection()
        closePanel()
        layers.toggleExterior()
    }

    mutating func reset() {
        clearSelection()
        closePanel()
        position.centre()
        camera.apply(.reset)
        clip.reset()
        layers = AtlasLayers()
    }
}

struct ContentView: View {
    private enum Sheet: String, Identifiable {
        case search, info
        var id: Self { self }
    }

    @State private var inspection = InspectionState()
    @State private var scene: AtlasScene?
    @State private var sheet: Sheet?
    @State private var labelsEnabled = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if let scene {
                workspace(scene)
                controls(scene)
            } else {
                ProgressView("Loading atlas…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background {
            RadialGradient(colors: [Color(red: 0.13, green: 0.20, blue: 0.27),
                                    Color(red: 0.035, green: 0.055, blue: 0.09)],
                           center: .center, startRadius: 0, endRadius: 580)
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .tint(.mint)
        .task {
            guard scene == nil else { return }
            let result = await AtlasLoader.load()
            guard !Task.isCancelled else { return }
            scene = inspection.load(result)
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .info:
                AtlasInfo(manifest: scene?.manifest)
            case .search:
                if let scene, let manifest = scene.manifest {
                    AtlasBrowser(manifest: manifest, selected: inspection.selection) { record in
                        inspection.select(record, in: scene, reveal: true)
                    }
                }
            }
        }
    }

    @MainActor
    static func headerAvailability(for scene: AtlasScene?) -> (about: Bool, search: Bool) {
        (about: scene != nil, search: scene?.manifest != nil)
    }

    private var header: some View {
        let availability = Self.headerAvailability(for: scene)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(BrainMapScene.headerTitle).font(.title2.bold())
                    Text(BrainMapScene.versionLabel).font(.caption.monospaced())
                }
                if let scene {
                    Text(scene.sourceBadge).font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            Spacer(minLength: 0)
            if availability.search {
                Button("Search", systemImage: "magnifyingglass") { sheet = .search }
            }
            Button("About Brain Map", systemImage: "info.circle") {
                guard Self.headerAvailability(for: scene).about else { return }
                sheet = .info
            }
            .disabled(!availability.about)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func workspace(_ scene: AtlasScene) -> some View {
        GeometryReader { proxy in
            let wide = ViewportGeometry.isWide(proxy.size)
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                InspectionViewport(scene: scene, inspection: $inspection, labelsEnabled: labelsEnabled)
                    .id(ObjectIdentifier(scene))
                if inspection.panel != nil || inspection.selection != nil {
                    drawer(scene, wide: wide, size: proxy.size)
                } else if !wide && scene.canClip {
                    Text(scene.manifest == nil
                         ? "Drag to rotate · Pinch to zoom"
                         : "Tap to identify · Drag to rotate · Pinch to zoom")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            }
        }
    }

    private func drawer(_ scene: AtlasScene, wide: Bool, size: CGSize) -> some View {
        let available = ViewportGeometry.sliceViewport(in: size)
        let height: CGFloat = inspection.panel == .layers ? 440 : 220
        let bottom = inspection.panel == .slice ? size.height - available.height : min(height, size.height * 0.5)
        return ScrollView {
            if inspection.panel == .slice, let session = inspection.sliceSession {
                ClipControlsView(
                    clipState: Binding(
                        get: { inspection.clip },
                        set: { if inspection.sliceSession == session { inspection.overrideSlices($0) } }
                    ),
                    position: $inspection.position,
                    proposal: inspection.sliceEntry.proposal,
                    advance: { inspection.advanceSlice(positionMm: $0, session: session) },
                    canReset: inspection.canResetSlices,
                    reset: { if inspection.sliceSession == session { inspection.resetSlices() } }
                )
            } else if let manifest = scene.manifest {
                if inspection.panel == .layers {
                    LayerPanel(manifest: manifest, layers: $inspection.layers)
                } else if let selection = inspection.selection {
                    StructureInspector(
                        record: selection,
                        surroundings: Binding(
                            get: { inspection.surroundings },
                            set: { value in
                                guard inspection.selection?.id == selection.id else { return }
                                inspection.surroundings = value
                            }
                        ),
                        close: { inspection.clearSelection() },
                        datasetName: manifest.dataset.name
                    )
                }
            }
        }
        .id(inspection.selection?.id)
        .id(inspection.panel)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 420)
        .frame(width: wide ? ViewportGeometry.sideWidth(in: size) : nil,
               height: wide ? nil : bottom)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, ViewportGeometry.drawerInset)
    }

    private func controls(_ scene: AtlasScene) -> some View {
        VStack(spacing: 0) {
            if !scene.canClip {
                Text("Slicing is unavailable on this renderer.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 0) {
                Menu {
                    ForEach(CameraPreset.allCases) { preset in
                        Button(preset == .reset ? "Reset camera" : preset.rawValue) {
                            inspection.camera.apply(preset)
                        }
                    }
                    if scene.manifest != nil {
                        Toggle("Labels", isOn: $labelsEnabled)
                    }
                } label: {
                    toolLabel("View", "view.3d")
                }
                if scene.manifest?.hasInterior == true {
                    let hidden = inspection.layers.exteriorHidden
                    Button {
                        inspection.toggleExterior()
                    } label: {
                        toolLabel(hidden ? "Show" : "Hide", hidden ? "eye" : "eye.slash", active: hidden)
                    }
                    .accessibilityLabel(hidden ? "Show exterior" : "Hide exterior")
                    .accessibilityHint("Toggles the hemispheres, cerebellum and brainstem shell")
                }
                if scene.manifest != nil {
                    Button {
                        inspection.togglePanel(.layers)
                    } label: {
                        toolLabel("Layers", "square.3.layers.3d", active: inspection.panel == .layers)
                    }
                    .accessibilityValue(inspection.panel == .layers ? "Open" : "Closed")
                }
                Button {
                    inspection.togglePanel(.slice)
                } label: {
                    toolLabel("Slice", "scissors", active: inspection.panel == .slice || inspection.clip.hasActiveClip)
                }
                .disabled(!scene.canClip)
                .accessibilityValue(sliceStatus)
                .accessibilityHint(scene.canClip ? "Adjust cutting planes" : "Slicing unavailable on this renderer")
                Button {
                    inspection.reset()
                } label: {
                    toolLabel("Reset", "arrow.counterclockwise")
                }
                .accessibilityHint("Resets the view, layers, selection and slices")
            }
            .buttonStyle(.plain)
            .padding(5)
            .frame(maxWidth: 480)
            .glassEffect(in: .rect(cornerRadius: 28))
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 14)
    }

    private var sliceStatus: String {
        let panel = inspection.panel == .slice ? "Open" : "Closed"
        return inspection.clip.hasActiveClip ? "\(panel), cuts active" : "\(panel), no cuts"
    }

    private func toolLabel(_ title: String, _ icon: String, active: Bool = false) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.title3)
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
        }
        .foregroundStyle(active ? Color.mint : Color.primary)
        .frame(maxWidth: .infinity, minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}

private struct InspectionViewport: View {
    let scene: AtlasScene
    @Binding var inspection: InspectionState
    let labelsEnabled: Bool
    @State private var projection: RealityViewCameraContent?
    @State private var labelSnapshot: LabelSnapshot?
    @State private var labelUpdates = LabelUpdates()

    private struct LabelFrame: Equatable {
        let enabled: Bool
        let geometry: ViewportGeometry
        let camera: BrainCameraState
        let clip: ClipPlaneState
        let layers: AtlasLayers
        let selection: AtlasStructureRecord?
        let surroundings: Float
    }

    private struct LabelSnapshot {
        let frame: LabelFrame
        let revision: UInt64
        let samples: [String: [ExteriorLabelPlacement.Sample]]
    }

    // RealityView can update again before its previous sample can be published.
    // Only the most recently sampled display may publish a result.
    private final class LabelUpdates {
        var frame: LabelFrame?
        var revision: UInt64 = 0
    }

    var body: some View {
        GeometryReader { proxy in
            let geometry = ViewportGeometry(size: proxy.size, position: inspection.position)
            let frame = LabelFrame(enabled: labelsEnabled && projection != nil && scene.manifest != nil,
                                   geometry: geometry, camera: inspection.camera, clip: inspection.clip,
                                   layers: inspection.layers, selection: inspection.selection,
                                   surroundings: inspection.surroundings)
            let snapshot = labelSnapshot
            let sampleRevision = snapshot?.frame == frame ? snapshot?.revision : nil
            RealityView { content in
                content.camera = .virtual
                content.add(scene.lens)
                content.add(scene.root)
                content.add(BrainMapScene.makeLightingRig())
                projection = content
            } update: { content in
                scene.update(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                             selected: inspection.selection, viewport: proxy.size,
                             surroundings: inspection.surroundings)
                guard labelUpdates.frame != frame else { return }
                labelUpdates.frame = frame
                labelUpdates.revision &+= 1
                let revision = labelUpdates.revision
                guard frame.enabled else { return }
                let samples = scene.exteriorLabelSamples(
                    in: CGRect(origin: .zero, size: geometry.size),
                    project: { content.project(point: $0, to: .local).map(geometry.workspacePoint) },
                    ray: { point in
                        guard let local = geometry.localPoint(point),
                              let ray = content.ray(through: local, in: .local, to: .scene) else { return nil }
                        return AtlasRay(origin: ray.origin, direction: ray.direction)
                    }
                )
                Task { @MainActor in
                    guard labelUpdates.revision == revision else { return }
                    labelSnapshot = LabelSnapshot(frame: frame, revision: revision, samples: samples)
                }
            }
            .frame(width: geometry.renderSize.width, height: geometry.renderSize.height)
            .position(geometry.renderCenter)
            .allowsHitTesting(false)

            // The viewport is already laid out beside or above every control panel.
            // The clipped viewport rectangle is the complete placement area.
            ExteriorLabelOverlay(workspace: CGRect(origin: .zero, size: geometry.size), exclusions: [],
                                 selectedID: frame.selection?.id, enabled: frame.enabled,
                                 manifest: scene.manifest, currentRevision: labelUpdates.revision,
                                 sampleRevision: sampleRevision ?? .max, samples: snapshot?.samples ?? [:])

            Color.clear
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 5)
                    .onChanged { value in
                        inspection.camera.updateDrag(translationWidth: Float(value.translation.width),
                                                     translationHeight: Float(value.translation.height))
                    }
                    .onEnded { _ in inspection.camera.commitDrag() })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { inspection.camera.updateMagnification(Float($0.magnification)) }
                    .onEnded { _ in inspection.camera.commitMagnification() })
                .gesture(SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture())
                    .onEnded { gesture in
                        switch gesture {
                        case .first:
                            inspection.camera.apply(.reset)
                        case .second(let event):
                            guard let point = geometry.localPoint(event.location),
                                  let ray = projection?.ray(through: point, in: .local, to: .scene) else {
                                inspection.clearSelection()
                                return
                            }
                            let hit = scene.pick(origin: ray.origin, direction: ray.direction)
                            inspection.select(hit, in: scene)
                        }
                    })
        }
        .clipped()
        .onChange(of: labelsEnabled) { _, enabled in
            if !enabled { labelSnapshot = nil }
        }
    }
}

#Preview {
    ContentView()
}
