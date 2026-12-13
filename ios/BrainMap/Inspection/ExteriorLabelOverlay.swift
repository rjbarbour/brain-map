import SwiftUI

/// Overlay the measured workspace. Exclusions and sample points share its coordinate system.
/// Advance currentRevision on every displayed scene or atlas change, including a toggle cycle.
struct ExteriorLabelOverlay: View {
    let workspace: CGRect
    let exclusions: [CGRect]
    let selectedID: String?
    let enabled: Bool
    let manifest: AtlasManifest?
    let currentRevision: UInt64
    let sampleRevision: UInt64
    let samples: [String: [ExteriorLabelPlacement.Sample]]
    var selectedInnerID: String? = nil
    var focusRequest: Int = 0
    var openExplanation: ((String) -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var weight
    private struct Measurement: Equatable {
        let name: String
        let typeSize: DynamicTypeSize
        let bold: Bool
        let size: CGSize
    }
    @State private var sizes: [String: Measurement] = [:]
    @AccessibilityFocusState private var innerIsFocused: Bool

    static func resolve(
        workspace: CGRect, exclusions: [CGRect], selectedID: String?,
        enabled: Bool, manifestPresent: Bool, currentRevision: UInt64, sampleRevision: UInt64,
        records: [ExteriorLabelPlacement.Record], exteriorIDs: Set<String>? = nil,
        selectedInnerID: String? = nil
    ) -> [ExteriorLabelPlacement.Placement] {
        guard enabled, manifestPresent, currentRevision == sampleRevision else { return [] }
        var seen = Set<String>()
        let candidates = records.compactMap { record -> ExteriorLabelPlacement.Record? in
            guard (exteriorIDs ?? ExteriorLabelSampling.entityNames).contains(record.id)
                    || (record.id == selectedInnerID && record.id == selectedID),
                  seen.insert(record.id).inserted else { return nil }
            return .init(id: record.id, size: record.size, samples: Array(record.samples.prefix(2)))
        }
        return ExteriorLabelPlacement.resolve(
            workspace: workspace, exclusions: exclusions, maximumCount: 4, selectedID: selectedID,
            enabled: enabled, manifestPresent: manifestPresent, records: candidates
        )
    }

    var body: some View {
        if enabled, let manifest, currentRevision == sampleRevision {
            let exterior = manifest.structures.filter { ExteriorLabelSampling.entityNames.contains($0.entityName) }
            let inner = selectedInnerID == selectedID
                ? manifest.structures.first(where: { $0.id == selectedInnerID }) : nil
            let subjects = exterior + (inner.map { [$0] } ?? [])
            let currentSize = typeSize
            let bold = weight == .bold
            let records = subjects.map { subject in
                let measured = sizes[subject.id]
                let valid = measured?.name == subject.displayName
                    && measured?.typeSize == currentSize && measured?.bold == bold
                return ExteriorLabelPlacement.Record(
                    id: subject.id, size: valid ? (measured?.size ?? .zero) : .zero,
                    samples: samples[subject.id] ?? []
                )
            }
            let placements = Self.resolve(
                workspace: workspace, exclusions: exclusions, selectedID: selectedID,
                enabled: enabled, manifestPresent: true, currentRevision: currentRevision,
                sampleRevision: sampleRevision, records: records, exteriorIDs: Set(exterior.map(\.id)),
                selectedInnerID: inner?.id
            )
            ZStack(alignment: .topLeading) {
                ForEach(subjects) { subject in
                    label(subject.displayName, interactive: subject.id == inner?.id)
                        .hidden()
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .onGeometryChange(for: Measurement.self) { proxy in
                            Measurement(name: subject.displayName, typeSize: currentSize,
                                        bold: bold, size: proxy.size)
                        } action: { size in
                            sizes[subject.id] = size
                        }
                }
                ForEach(placements, id: \.id) { placement in
                    if let subject = subjects.first(where: { $0.id == placement.id }) {
                        placedLabel(subject, interactive: subject.id == inner?.id)
                            .position(x: placement.rect.midX - workspace.minX,
                                      y: placement.rect.midY - workspace.minY)
                    }
                }
            }
            .frame(width: workspace.width, height: workspace.height, alignment: .topLeading)
            .transaction { $0.animation = nil }
            .onChange(of: focusRequest) { _, request in
                if request != 0 { innerIsFocused = true }
            }
        }
    }

    @ViewBuilder
    private func placedLabel(_ subject: AtlasStructureRecord, interactive: Bool) -> some View {
        if interactive, let openExplanation {
            Button { openExplanation(subject.id) } label: {
                label(subject.displayName, interactive: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(subject.displayName), \(subject.side)")
            .accessibilityHint("Opens the anatomy explanation.")
            .accessibilityFocused($innerIsFocused)
        } else {
            label(subject.displayName, interactive: interactive)
                .allowsHitTesting(false)
        }
    }

    private func label(_ name: String, interactive: Bool) -> some View {
        Text(verbatim: name)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .frame(minWidth: interactive ? 44 : nil, minHeight: interactive ? 44 : nil)
            .fixedSize()
    }
}
