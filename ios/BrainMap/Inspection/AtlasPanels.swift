import SwiftUI

struct LayerPanel: View {
    let manifest: AtlasManifest
    @Binding var layers: AtlasLayers

    // Keep the order of the first occurrence of each tier in this atlas.
    private var groups: [AtlasStructureRecord] {
        var seen = Set<String>()
        return manifest.structures.filter { seen.insert($0.tier).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelRow {
                Label("Layers", systemImage: "square.3.layers.3d")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                Button("Show all") { layers = AtlasLayers() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityHint("Restores all layers to full opacity")
            }
            ForEach(groups, id: \.tier) { group in
                layerRow(group)
            }
        }
        .padding(16)
    }

    private func layerRow(_ group: AtlasStructureRecord) -> some View {
        let level = Binding<Float>(
            get: { layers.opacity[group.tier] ?? 1 },
            set: { layers.setOpacity($0, for: group.tier) }
        )
        let visible = level.wrappedValue > 0
        return PanelRow {
            Button {
                level.wrappedValue = visible ? 0 : 1
            } label: {
                Label(group.layerName, systemImage: visible ? "eye" : "eye.slash")
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(visible ? "Hide" : "Show") \(group.layerName)")
        } trailing: {
            Slider(value: level, in: 0...1)
                .frame(minWidth: 100, maxWidth: 156)
                .accessibilityLabel("\(group.layerName) opacity")
        }
    }
}

struct StructureInspector: View {
    let record: AtlasStructureRecord
    @Binding var surroundings: Float
    let close: () -> Void
    let datasetName: String
    var openExplanation: (() -> Void)? = nil
    var explanationFocusRequest: Int = 0
    @AccessibilityFocusState private var explanationIsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle().fill(record.swatch).frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                Text(record.displayName)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Close inspector")
            }
            Text("\(record.layerName) · \(record.side)")
                .font(.subheadline)
            if let openExplanation {
                Button("Anatomy explanation", systemImage: "book", action: openExplanation)
                    .frame(minHeight: 44)
                    .accessibilityFocused($explanationIsFocused)
                    .onChange(of: explanationFocusRequest) { _, request in
                        if request != 0 { explanationIsFocused = true }
                    }
            }
            surroundingsControl
            centroid
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("\(datasetName) · \(record.license)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    // Reserve the endpoint announcements for completely hidden or restored peers.
    private var percentage: String {
        if surroundings > 0 && surroundings < 0.01 { return "Less than 1%" }
        if surroundings > 0.99 && surroundings < 1 { return "Over 99%" }
        return surroundings.formatted(.percent.precision(.fractionLength(0)))
    }

    private var surroundingsControl: some View {
        return VStack(alignment: .leading, spacing: 0) {
            Text("Surroundings · \(percentage)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                Slider(value: $surroundings, in: 0...1)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Surroundings")
                    .accessibilityValue(percentage)
                    .accessibilityHint("Adjusts the opacity of other visible structures.")
                Button {
                    surroundings = 1
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Restore surroundings to 100%")
                .disabled(surroundings == 1)
            }
        }
    }

    @ViewBuilder
    private var centroid: some View {
        if let center = record.centroidMniMm, center.count == 3 {
            let coordinates = zip(["X", "Y", "Z"], center).map { axis, value in
                let number = abs(value) < 0.05 ? "0.0" : String(format: "%+.1f", value)
                return "\(axis)\u{00a0}\(number)"
            }
            Text("MNI152 centroid (mm)  \(coordinates.joined(separator: "   "))")
        } else {
            Text("MNI152 centroid unavailable")
        }
    }
}

/// Keep both controls readable when the drawer is narrow or text is large.
private struct PanelRow<Leading: View, Trailing: View>: View {
    let leading: Leading
    let trailing: Trailing

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                leading.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                trailing
            }
            VStack(alignment: .leading, spacing: 4) {
                leading
                trailing
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
