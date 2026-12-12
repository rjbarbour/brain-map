import SwiftUI

enum ClipAxis: String {
    case sagittal = "Sagittal"
    case coronal = "Coronal"
    case axial = "Axial"

    var title: String {
        switch self {
        case .sagittal: "\(rawValue) (L–R)"
        case .coronal: "\(rawValue) (P–A)"
        case .axial: "\(rawValue) (I–S)"
        }
    }

    var increasingDirection: String {
        switch self {
        case .sagittal: "Left to right"
        case .coronal: "Posterior to anterior"
        case .axial: "Inferior to superior"
        }
    }

    func retainedSide(for state: ClipAxisState) -> String {
        guard state.isEnabled else { return "Off" }
        switch self {
        case .sagittal: return state.flipDirection ? "Keeps right of plane" : "Keeps left of plane"
        case .coronal: return state.flipDirection ? "Keeps front of plane" : "Keeps back of plane"
        case .axial: return state.flipDirection ? "Keeps top of plane" : "Keeps bottom of plane"
        }
    }

    var accessibilityLabel: String { "\(rawValue) position" }
}

struct ClipPositionText {
    let visible: String
    let spoken: String

    init(positionMm: Float) {
        let rounded = positionMm.rounded()
        let magnitude = String(format: "%.0f", rounded.magnitude)
        let unit = rounded.magnitude == 1 ? "millimetre" : "millimetres"
        let sign: (symbol: String, word: String)
        if rounded == 0 {
            sign = ("", "")
        } else {
            sign = rounded < 0 ? ("-", "minus ") : ("+", "plus ")
        }
        visible = "\(sign.symbol)\(magnitude) mm"
        spoken = "\(sign.word)\(magnitude) \(unit)"
    }
}

/// Store exact steps so resizing the viewport never accumulates point rounding.
struct ViewportPosition: Equatable, Sendable {
    private var steps = 0

    /// Fraction of the usable height, positive towards the bottom of the screen.
    var fraction: Double { Double(steps) / 20 }
    var canMoveUp: Bool { steps > -5 }
    var canMoveDown: Bool { steps < 5 }

    mutating func moveUp() {
        if canMoveUp { steps -= 1 }
    }

    mutating func moveDown() {
        if canMoveDown { steps += 1 }
    }

    mutating func centre() { steps = 0 }

    fileprivate var spokenPosition: String {
        if steps == 0 { return "Centred" }
        return "\(abs(steps) * 5)% \(steps < 0 ? "above" : "below") centre"
    }
}

struct ClipControlsView: View {
    @Binding var clipState: ClipPlaneState
    @Binding var position: ViewportPosition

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

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Position")
                    Spacer(minLength: 8)
                    positionButtons
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Position")
                    positionButtons
                }
            }
            .font(.subheadline.weight(.medium))

            axisRow(
                plane: .sagittal,
                axis: $clipState.sagittal,
                range: clipState.sagittalRangeMm
            )
            axisRow(
                plane: .coronal,
                axis: $clipState.coronal,
                range: clipState.coronalRangeMm
            )
            axisRow(
                plane: .axial,
                axis: $clipState.axial,
                range: clipState.axialRangeMm
            )
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: 420)
    }

    private var positionButtons: some View {
        HStack(spacing: 8) {
            Button {
                position.moveUp()
            } label: {
                Image(systemName: "arrow.up")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Move up")
            .accessibilityValue(position.spokenPosition)
            .disabled(!position.canMoveUp)

            Button {
                position.centre()
            } label: {
                Text("Centre")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityValue(position.spokenPosition)

            Button {
                position.moveDown()
            } label: {
                Image(systemName: "arrow.down")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Move down")
            .accessibilityValue(position.spokenPosition)
            .disabled(!position.canMoveDown)
        }
    }

    private func axisRow(
        plane: ClipAxis,
        axis: Binding<ClipAxisState>,
        range: ClosedRange<Float>
    ) -> some View {
        let title = plane.title
        let retainedSide = plane.retainedSide(for: axis.wrappedValue)
        let position = ClipPositionText(positionMm: axis.wrappedValue.positionMm)
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                Toggle(isOn: axis.isEnabled) {
                    Text(title)
                        .font(.caption.weight(.medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel("\(plane.rawValue), \(plane.increasingDirection)")

                Spacer()

                Text(position.visible)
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
                .accessibilityValue(retainedSide)
            }

            Text("\(plane.increasingDirection) · \(retainedSide)")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)

            Slider(
                value: Binding(
                    get: { Double(axis.wrappedValue.positionMm) },
                    set: { axis.wrappedValue.positionMm = Float($0) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .disabled(!axis.wrappedValue.isEnabled)
            .accessibilityLabel(plane.accessibilityLabel)
            .accessibilityValue(position.spoken)
        }
    }
}
