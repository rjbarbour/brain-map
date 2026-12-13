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
    private var containingRegionReturn: ContainingRegionReturn?
    var canReturnFromContainingRegion: Bool { containingRegionReturn != nil }

    private final class ContainingRegionReturn {
        weak var scene: AtlasScene?
        let inspection: InspectionState
        let card: AnatomyCardPresentation

        init(scene: AtlasScene, inspection: InspectionState, card: AnatomyCardPresentation) {
            self.scene = scene
            self.inspection = inspection
            self.card = card
        }
    }

    mutating func load(_ result: AtlasLoadResult) -> AtlasScene {
        self = InspectionState()
        if case let .loaded(_, manifest) = result {
            clip.updateBounds(manifest.boundsMniMm)
        }
        return AtlasScene(result: result, clip: clip)
    }

    mutating func select(_ record: AtlasStructureRecord?, in scene: AtlasScene, reveal: Bool = false) {
        guard let record,
              let current = scene.selectableRecord(id: record.id) else {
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

    func selectedCard(in scene: AtlasScene) -> AnatomyCardPresentation? {
        guard let id = selection?.id, scene.selectableRecord(id: id) != nil else { return nil }
        return AnatomyCardAdapter.selected(recordID: id, isPreview: false)
    }

    func cardTarget(
        for card: AnatomyCardPresentation, side: AnatomyCardPresentation.Side?, in scene: AtlasScene
    ) -> AtlasStructureRecord? {
        guard scene.manifest != nil,
              AnatomyCardAdapter.reading(conceptID: card.content.conceptID, side: card.side) == card,
              card.side == nil || side == nil || card.side == side,
              let side = card.side ?? side,
              let resolved = AnatomyCardAdapter.reading(conceptID: card.content.conceptID, side: side)
        else { return nil }
        let id: String
        switch resolved.target {
        case let .selected(recordID), let .containingRegionOnly(recordID, _):
            id = recordID
        case nil:
            return nil
        }
        guard let record = scene.selectableRecord(id: id),
              record.hemisphere.caseInsensitiveCompare(side == .left ? "left" : "right") == .orderedSame
        else { return nil }
        return record
    }

    @discardableResult
    mutating func showContainingRegion(
        for card: AnatomyCardPresentation, side: AnatomyCardPresentation.Side?, in scene: AtlasScene
    ) -> Bool {
        guard AnatomyCardAdapter.isGrouped(conceptID: card.content.conceptID) else { return false }
        return showCardTarget(for: card, side: side, in: scene)
    }

    @discardableResult
    mutating func showCardTarget(
        for card: AnatomyCardPresentation, side: AnatomyCardPresentation.Side?, in scene: AtlasScene
    ) -> Bool {
        guard containingRegionReturn == nil,
              let record = cardTarget(for: card, side: side, in: scene) else { return false }
        containingRegionReturn = ContainingRegionReturn(scene: scene, inspection: self, card: card)
        select(record, in: scene, reveal: true)
        surroundings = 0
        return true
    }

    mutating func returnFromContainingRegion(in scene: AtlasScene) -> AnatomyCardPresentation? {
        guard let saved = containingRegionReturn else { return nil }
        guard saved.scene === scene else {
            containingRegionReturn = nil
            return nil
        }
        self = saved.inspection
        return saved.card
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

    mutating func closePanel() {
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

/// One network visit. Reading does not write to the saved or live inspection.
@MainActor
struct NetworkVisit {
    let presentation: NetworkPresentation
    private let snapshot: InspectionState
    private weak var scene: AtlasScene?
    private(set) var conceptID: String
    private(set) var side: AnatomyCardPresentation.Side?
    private(set) var currentEvidence: CircadianEvidenceV1.Record?
    var surroundings: Float = 0.2

    var originalPanel: InspectionState.Panel? { snapshot.panel }
    var originallySelected: Bool { snapshot.selection != nil }

    init?(presentation: NetworkPresentation = .circadian, conceptID: String,
          side: AnatomyCardPresentation.Side?, inspection: InspectionState, scene: AtlasScene) {
        guard scene.manifest != nil, presentation.node(id: conceptID) != nil else { return nil }
        self.presentation = presentation
        self.snapshot = inspection
        self.scene = scene
        self.conceptID = conceptID
        self.side = side
    }

    var participantIDs: Set<String> {
        Set(presentation.nodes.flatMap { node in
            [node.recordID(for: .left), node.recordID(for: .right)].compactMap { $0 }
        })
    }

    var visibility: AtlasNetworkVisibility {
        AtlasNetworkVisibility(participantIDs: participantIDs, surroundings: surroundings)
    }

    func belongs(to scene: AtlasScene) -> Bool { self.scene === scene }

    @discardableResult
    mutating func select(_ id: String) -> Bool {
        guard scene != nil, presentation.node(id: id) != nil else { return false }
        conceptID = id
        currentEvidence = nil
        return true
    }

    @discardableResult
    mutating func step(forward: Bool) -> Bool {
        guard scene != nil, let step = presentation.step(from: conceptID, forward: forward) else { return false }
        conceptID = step.destination
        currentEvidence = step.relationship
        return true
    }

    @discardableResult
    mutating func tap(_ record: AtlasStructureRecord, in scene: AtlasScene) -> Bool {
        guard belongs(to: scene), let current = scene.selectableRecord(id: record.id),
              scene.effectiveOpacity(for: current) > 0,
              let id = presentation.conceptID(for: current.id),
              let node = presentation.node(id: id) else { return false }
        if node.recordID(for: .left) == current.id, current.hemisphere.lowercased() == "left" {
            side = .left
        } else if node.recordID(for: .right) == current.id, current.hemisphere.lowercased() == "right" {
            side = .right
        } else {
            return false
        }
        return select(id)
    }

    func availableSides(inspection: InspectionState, in scene: AtlasScene) -> [AnatomyCardPresentation.Side] {
        guard belongs(to: scene) else { return [] }
        return [AnatomyCardPresentation.Side.left, .right].filter {
            target(side: $0, inspection: inspection, in: scene) != nil
        }
    }

    private func target(
        side: AnatomyCardPresentation.Side, inspection: InspectionState, in scene: AtlasScene
    ) -> AtlasStructureRecord? {
        guard self.side == nil || self.side == side,
              let expected = presentation.node(id: conceptID)?.recordID(for: side),
              let card = AnatomyCardAdapter.reading(conceptID: conceptID, side: self.side),
              let target = inspection.cardTarget(for: card, side: side, in: scene),
              target.id == expected else { return nil }
        return target
    }

    @discardableResult
    mutating func show(side: AnatomyCardPresentation.Side?, inspection: inout InspectionState,
                       in scene: AtlasScene) -> Bool {
        guard belongs(to: scene), let requested = side ?? self.side,
              let target = target(side: requested, inspection: inspection, in: scene) else { return false }
        inspection.select(target, in: scene, reveal: true)
        self.side = requested
        return true
    }

    @discardableResult
    mutating func restore(inspection: inout InspectionState, in scene: AtlasScene) -> Bool {
        guard belongs(to: scene) else { return false }
        inspection = snapshot
        self.scene = nil
        return true
    }
}

struct ContentView: View {
    private enum Sheet: String, Identifiable {
        case search, info, anatomy, networks
        var id: Self { self }
    }
    private enum CardSource: Equatable {
        case inspector, label
    }
    private struct ReadingReturn {
        let host: Sheet
        let source: CardSource?
        let searchRoot: AnatomyCardPresentation?
        let query: String
        let labelsEnabled: Bool
        let journey: RelatedAreaJourney
    }
    private enum NetworkOrigin {
        case list
        case card(ReadingReturn)
    }

    @State private var inspection = InspectionState()
    @State private var scene: AtlasScene?
    @State private var sheet: Sheet?
    @State private var labelsEnabled = false
    @State private var searchExplanation: AnatomyCardPresentation?
    @State private var searchQuery = ""
    @State private var journey: RelatedAreaJourney?
    @State private var readingReturn: ReadingReturn?
    @State private var dismissingForReveal = false
    @State private var returnedExplanation = false
    @State private var cardSource: CardSource?
    @State private var restoredFocus: CardSource?
    @State private var focusRequest = 0
    @State private var networkVisit: NetworkVisit?
    @State private var networkOrigin: NetworkOrigin?
    @State private var networkDetailsExpanded = true
    @State private var labelsBeforeNetwork = false
    @State private var returnedFromNetwork = false
    @AccessibilityFocusState private var networkListFocused: Bool
    @AccessibilityFocusState private var networksButtonFocused: Bool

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
            searchExplanation = nil
            journey = nil
            readingReturn = nil
            networkVisit = nil
            networkOrigin = nil
            scene = inspection.load(result)
        }
        .sheet(item: $sheet, onDismiss: restoreCardSourceFocus) { item in
            switch item {
            case .info:
                AtlasInfo(manifest: scene?.manifest)
            case .search:
                if let scene, let manifest = scene.manifest {
                    AtlasBrowser(
                        manifest: manifest, selected: inspection.selection,
                        searchText: $searchQuery, explanation: searchExplanationBinding(in: scene),
                        directExplanation: { record in
                            guard scene.selectableRecord(id: record.id) != nil else { return nil }
                            return AnatomyCardAdapter.selected(recordID: record.id, isPreview: false)
                        },
                        backOneVisit: { backOneVisit(in: scene) },
                        cardDestination: { close in
                            AnyView(readingCard(in: scene, host: .search, close: close))
                        }
                    ) { record in
                        inspection.select(record, in: scene, reveal: true)
                    }
                }
            case .anatomy:
                if let scene {
                    NavigationStack {
                        readingCard(in: scene, host: .anatomy) { sheet = nil }
                    }
                }
            case .networks:
                if let scene, scene.manifest != nil { networkList(in: scene) }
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
            if networkVisit != nil, let scene {
                Button("Back from network", systemImage: "chevron.backward") { leaveNetwork(in: scene) }
            } else if availability.search {
                Button("Networks", systemImage: "point.3.connected.trianglepath.dotted") {
                    sheet = .networks
                }
                .accessibilityFocused($networksButtonFocused)
                Button("Search", systemImage: "magnifyingglass") {
                    searchQuery = ""
                    searchExplanation = nil
                    journey = nil
                    returnedExplanation = false
                    sheet = .search
                }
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
                InspectionViewport(scene: scene, inspection: $inspection,
                                   labelsEnabled: labelsEnabled && networkVisit == nil,
                                   labelFocusRequest: restoredFocus == .label ? focusRequest : 0,
                                   networkVisit: networkVisit, onNetworkTap: { record in
                    updateNetwork(in: scene) { $0.tap(record, in: scene) }
                }) { id in
                    openSelectedCard(id: id, in: scene, source: .label)
                }
                    .id(ObjectIdentifier(scene))
                if let visit = networkVisit, inspection.panel == nil {
                    networkViewportReservation(visit, in: scene, wide: wide, size: proxy.size)
                } else if inspection.panel != nil || inspection.selection != nil {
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
            .overlay(alignment: wide ? .trailing : .bottom) {
                if let visit = networkVisit, inspection.panel == nil {
                    networkPanel(visit, in: scene, wide: wide, size: proxy.size)
                }
            }
        }
    }

    /// Keep the entry viewport dimensions while the network panel overlays it.
    @ViewBuilder
    private func networkViewportReservation(_ visit: NetworkVisit, in scene: AtlasScene, wide: Bool,
                                            size: CGSize) -> some View {
        if visit.originalPanel != nil || visit.originallySelected {
            if wide {
                Color.clear.frame(width: ViewportGeometry.sideWidth(in: size) + ViewportGeometry.drawerInset * 2)
            } else {
                let preferred: CGFloat = switch visit.originalPanel {
                case .layers: 440
                case .slice: 320
                case nil: 220
                }
                Color.clear.frame(height: min(preferred, size.height * 0.5))
            }
        } else if !wide && scene.canClip {
            Text("Tap to identify · Drag to rotate · Pinch to zoom")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .hidden()
                .accessibilityHidden(true)
        }
    }

    private func networkList(in scene: AtlasScene) -> some View {
        NavigationStack {
            List {
                Button(NetworkPresentation.circadian.title) {
                    enterNetwork(in: scene, conceptID: "S", side: nil, origin: .list)
                }
                .accessibilityFocused($networkListFocused)
            }
            .navigationTitle("Networks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        sheet = nil
                    }
                }
            }
            .onAppear { networkListFocused = true }
            .onDisappear {
                if networkVisit == nil { networksButtonFocused = true }
            }
        }
    }

    private func networkPanel(_ visit: NetworkVisit, in scene: AtlasScene, wide: Bool, size: CGSize) -> some View {
        VStack(spacing: 0) {
            Button {
                networkDetailsExpanded.toggle()
            } label: {
                Label(networkDetailsExpanded ? "Hide network details" : "Show network details",
                      systemImage: networkDetailsExpanded ? "chevron.down" : "chevron.up")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(networkDetailsExpanded ? "Expanded" : "Collapsed")
            if networkDetailsExpanded {
                ScrollView {
                    networkDetails(visit, in: scene)
                        .padding([.horizontal, .bottom], 16)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: 420)
        .frame(width: wide ? ViewportGeometry.sideWidth(in: size) : nil,
               height: networkDetailsExpanded && !wide ? min(300, size.height * 0.42) : nil)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, ViewportGeometry.drawerInset)
    }

    private func networkDetails(_ visit: NetworkVisit, in scene: AtlasScene) -> some View {
        NetworkView(
                presentation: visit.presentation, conceptID: visit.conceptID, side: visit.side,
                currentEvidence: visit.currentEvidence,
                availability: networkAvailability(visit, in: scene),
                availableSides: visit.availableSides(inspection: inspection, in: scene),
                surroundings: Binding(
                    get: { networkVisit?.surroundings ?? 0.2 },
                    set: { value in updateNetwork(in: scene) { $0.surroundings = value } }
                ),
                onSelect: { id in updateNetwork(in: scene) { $0.select(id) } },
                onStep: { forward in updateNetwork(in: scene) { $0.step(forward: forward) } },
                onShow: { side in
                    guard var current = networkVisit, self.scene === scene,
                          current.conceptID == visit.conceptID, current.side == visit.side,
                          current.show(side: side, inspection: &inspection, in: scene) else { return }
                    networkVisit = current
                }
        )
    }

    private func networkAvailability(_ visit: NetworkVisit, in scene: AtlasScene) -> String {
        let node = visit.presentation.node(id: visit.conceptID)
        func status(_ side: AnatomyCardPresentation.Side) -> String {
            guard let id = node?.recordID(for: side) else { return "No mesh in this atlas" }
            switch scene.networkAvailability(for: id, layers: inspection.layers, clip: inspection.clip) {
            case .missing: return "No mesh in this atlas"
            case .hidden: return "Hidden by Layers"
            case .clipped: return "Removed by the current cut"
            case .visible: return "Available in the atlas"
            }
        }
        if let side = visit.side { return status(side) }
        return "Left: \(status(.left)). Right: \(status(.right))."
    }

    private func enterNetwork(
        in scene: AtlasScene, conceptID: String, side: AnatomyCardPresentation.Side?, origin: NetworkOrigin
    ) {
        guard self.scene === scene, networkVisit == nil,
              let visit = NetworkVisit(conceptID: conceptID, side: side, inspection: inspection, scene: scene)
        else { return }
        networkOrigin = origin
        labelsBeforeNetwork = labelsEnabled
        networkDetailsExpanded = true
        networkVisit = visit
        inspection.closePanel()
        dismissingForReveal = true
        sheet = nil
    }

    private func updateNetwork(in scene: AtlasScene, _ update: (inout NetworkVisit) -> Void) {
        guard var visit = networkVisit, self.scene === scene, visit.belongs(to: scene) else { return }
        update(&visit)
        networkVisit = visit
    }

    private func leaveNetwork(in scene: AtlasScene) {
        guard var visit = networkVisit else { return }
        let origin = networkOrigin
        networkVisit = nil
        networkOrigin = nil
        guard self.scene === scene, visit.restore(inspection: &inspection, in: scene) else { return }
        labelsEnabled = labelsBeforeNetwork
        switch origin {
        case .list:
            sheet = .networks
        case let .card(saved) where saved.journey.belongs(to: scene):
            journey = saved.journey
            cardSource = saved.source
            searchExplanation = saved.searchRoot
            searchQuery = saved.query
            returnedFromNetwork = true
            sheet = saved.host
        default:
            networksButtonFocused = true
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
                        datasetName: manifest.dataset.name,
                        openExplanation: inspectorExplanation(for: selection, in: scene),
                        explanationFocusRequest: restoredFocus == .inspector ? focusRequest : 0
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
                    if scene.manifest != nil, networkVisit == nil {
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
            if inspection.canReturnFromContainingRegion, networkVisit == nil {
                Button("Return to explanation", systemImage: "arrow.uturn.backward") {
                    returnToReading(in: scene)
                }
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 14)
    }

    private func inspectorExplanation(for record: AtlasStructureRecord, in scene: AtlasScene) -> (() -> Void)? {
        guard inspection.selectedCard(in: scene) != nil else { return nil }
        return { openSelectedCard(id: record.id, in: scene, source: .inspector) }
    }

    private func openSelectedCard(id: String, in scene: AtlasScene, source: CardSource) {
        guard self.scene === scene, inspection.selection?.id == id,
              let card = inspection.selectedCard(in: scene),
              let started = RelatedAreaJourney(root: card, inspection: inspection, scene: scene) else { return }
        journey = started
        cardSource = source
        sheet = .anatomy
    }

    private func restoreCardSourceFocus() {
        if !dismissingForReveal, let cardSource {
            restoredFocus = cardSource
            focusRequest += 1
        }
        dismissingForReveal = false
        cardSource = nil
        journey = nil
        searchExplanation = nil
        returnedExplanation = false
        returnedFromNetwork = false
    }

    private func searchExplanationBinding(in scene: AtlasScene) -> Binding<AnatomyCardPresentation?> {
        Binding(get: { searchExplanation }, set: { card in
            returnedExplanation = false
            guard self.scene === scene, let card,
                  let started = RelatedAreaJourney(root: card, inspection: inspection, scene: scene) else {
                searchExplanation = nil
                journey = nil
                return
            }
            searchExplanation = card
            journey = started
        })
    }

    @ViewBuilder
    private func readingCard(in scene: AtlasScene, host: Sheet, close: @escaping () -> Void) -> some View {
        if let journey, journey.belongs(to: scene),
           host != .anatomy || inspection.selectedCard(in: scene) == journey.rootCard {
            let card = journey.card
            let sides = revealSides(for: journey, in: scene, host: host)
            AnatomyCardView(
                presentation: card, canShowContainingRegion: !sides.isEmpty, availableSides: sides,
                focusShowOnAppear: returnedExplanation, related: journey.options,
                returnFocus: journey.currentFocus, onFollow: { id in
                    guard var current = self.journey, self.scene === scene,
                          current.revision == journey.revision, current.card == card,
                          current.follow(id, inspection: &inspection, scene: scene) else { return }
                    returnedExplanation = false
                    returnedFromNetwork = false
                    self.journey = current
                }, onNetwork: {
                    guard self.journey?.revision == journey.revision, self.journey?.card == card else { return }
                    let saved = ReadingReturn(host: host, source: cardSource, searchRoot: searchExplanation,
                                              query: searchQuery, labelsEnabled: labelsEnabled, journey: journey)
                    enterNetwork(in: scene, conceptID: card.content.conceptID, side: card.side, origin: .card(saved))
                }, focusNetworkOnAppear: returnedFromNetwork, onShow: { side in
                    guard self.journey?.revision == journey.revision, self.journey?.card == card else { return }
                    showReadingTarget(journey, side: side, in: scene, host: host)
                }
            )
            .id(journey.revision)
            .navigationBarBackButtonHidden()
            .interactiveDismissDisabled(journey.canGoBack)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(journey.canGoBack || host == .search ? "Back" : "Done") {
                        if !backOneVisit(in: scene) { close() }
                    }
                }
            }
        }
    }

    private func backOneVisit(in scene: AtlasScene) -> Bool {
        guard var current = journey, self.scene === scene,
              current.back(inspection: &inspection, scene: scene) else { return false }
        returnedExplanation = false
        returnedFromNetwork = false
        journey = current
        return true
    }

    private func revealSides(for journey: RelatedAreaJourney, in scene: AtlasScene, host: Sheet)
        -> [AnatomyCardPresentation.Side] {
        guard !inspection.canReturnFromContainingRegion,
              host == .search || journey.canGoBack else { return [] }
        return [AnatomyCardPresentation.Side.left, .right].filter {
            inspection.cardTarget(for: journey.card, side: $0, in: scene) != nil
        }
    }

    private func showReadingTarget(
        _ journey: RelatedAreaJourney, side: AnatomyCardPresentation.Side?, in scene: AtlasScene, host: Sheet
    ) {
        guard self.scene === scene, journey.belongs(to: scene),
              inspection.showCardTarget(for: journey.card, side: side, in: scene) else { return }
        readingReturn = ReadingReturn(host: host, source: cardSource, searchRoot: searchExplanation,
                                      query: searchQuery, labelsEnabled: labelsEnabled, journey: journey)
        dismissingForReveal = true
        sheet = nil
    }

    private func returnToReading(in scene: AtlasScene) {
        guard let saved = readingReturn else { return }
        readingReturn = nil
        guard inspection.returnFromContainingRegion(in: scene) == saved.journey.card,
              saved.journey.belongs(to: scene) else { return }
        journey = saved.journey
        cardSource = saved.source
        searchExplanation = saved.searchRoot
        searchQuery = saved.query
        labelsEnabled = saved.labelsEnabled
        returnedExplanation = true
        sheet = saved.host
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
    let labelFocusRequest: Int
    let networkVisit: NetworkVisit?
    let onNetworkTap: (AtlasStructureRecord) -> Void
    let openExplanation: (String) -> Void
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

    private var displayedSelection: AtlasStructureRecord? {
        guard let networkVisit else { return inspection.selection }
        guard networkVisit.belongs(to: scene), let side = networkVisit.side,
              let id = networkVisit.presentation.node(id: networkVisit.conceptID)?.recordID(for: side),
              scene.networkAvailability(for: id, layers: inspection.layers, clip: inspection.clip) == .visible
        else { return nil }
        return scene.selectableRecord(id: id)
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
            let selectedInner = scene.selectedInnerLabelRecord(frame.selection)
            RealityView { content in
                content.camera = .virtual
                content.add(scene.lens)
                content.add(scene.root)
                content.add(BrainMapScene.makeLightingRig())
                projection = content
            } update: { content in
                scene.update(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                             selected: displayedSelection, viewport: proxy.size,
                             surroundings: inspection.surroundings, network: networkVisit?.visibility)
                guard labelUpdates.frame != frame else { return }
                labelUpdates.frame = frame
                labelUpdates.revision &+= 1
                let revision = labelUpdates.revision
                guard frame.enabled else { return }
                let samples = scene.exteriorLabelSamples(
                    in: CGRect(origin: .zero, size: geometry.size),
                    selectedInner: selectedInner,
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

            Color.clear
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture())
                    .onEnded { gesture in
                        switch gesture {
                        case .first:
                            inspection.camera.apply(.reset)
                        case .second(let event):
                            guard let point = geometry.localPoint(event.location),
                                  let ray = projection?.ray(through: point, in: .local, to: .scene) else {
                                if networkVisit == nil { inspection.clearSelection() }
                                return
                            }
                            let hit = scene.pick(origin: ray.origin, direction: ray.direction)
                            if networkVisit != nil {
                                if let hit { onNetworkTap(hit) }
                            } else {
                                inspection.select(hit, in: scene)
                            }
                        }
                    })

            // Panels are outside the viewport. Only the verified inner label handles a tap.
            ExteriorLabelOverlay(workspace: CGRect(origin: .zero, size: geometry.size), exclusions: [],
                                 selectedID: frame.selection?.id, enabled: frame.enabled,
                                 manifest: scene.manifest, currentRevision: labelUpdates.revision,
                                 sampleRevision: sampleRevision ?? .max, samples: snapshot?.samples ?? [:],
                                 selectedInnerID: selectedInner?.id, focusRequest: labelFocusRequest) { id in
                guard frame == labelUpdates.frame, sampleRevision == labelUpdates.revision else { return }
                openExplanation(id)
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 5)
            .onChanged { value in
                inspection.camera.updateDrag(translationWidth: Float(value.translation.width),
                                             translationHeight: Float(value.translation.height))
            }
            .onEnded { _ in inspection.camera.commitDrag() })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { inspection.camera.updateMagnification(Float($0.magnification)) }
            .onEnded { _ in inspection.camera.commitMagnification() })
        .clipped()
        .onChange(of: labelsEnabled) { _, enabled in
            if !enabled { labelSnapshot = nil }
        }
    }
}

#Preview {
    ContentView()
}
