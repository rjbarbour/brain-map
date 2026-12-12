import SwiftUI

struct ClipControlsView: View {
    @Binding var clipState: ClipPlaneState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("3-Axis Slice (MNI mm)", systemImage: "scissors")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Reset Slices") {
                    clipState.reset()
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!clipState.hasActiveClip)
            }

            axisRow(
                title: "Sagittal (L–R)",
                axis: $clipState.sagittal,
                range: clipState.sagittalRangeMm
            )
            axisRow(
                title: "Coronal (F–B)",
                axis: $clipState.coronal,
                range: clipState.coronalRangeMm
            )
            axisRow(
                title: "Axial (T–B)",
                axis: $clipState.axial,
                range: clipState.axialRangeMm
            )
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: 420)
    }

    private func axisRow(
        title: String,
        axis: Binding<ClipAxisState>,
        range: ClosedRange<Float>
    ) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Toggle(isOn: axis.isEnabled) {
                    Text(title)
                        .font(.caption.weight(.medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Spacer()

                Text(String(format: "%+.0f mm", axis.wrappedValue.positionMm))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .trailing)

                Button {
                    axis.wrappedValue.flipDirection.toggle()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!axis.wrappedValue.isEnabled)
                .accessibilityLabel("Flip \(title) cut side")
            }

            Slider(
                value: Binding(
                    get: { Double(axis.wrappedValue.positionMm) },
                    set: { axis.wrappedValue.positionMm = Float($0) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .disabled(!axis.wrappedValue.isEnabled)
        }
    }
}
