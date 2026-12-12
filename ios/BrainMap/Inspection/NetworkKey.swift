import SwiftUI

struct NetworkKey: View {
    enum Kind: Equatable {
        case direct
        case indirect(relay: String)
        case association
        case containment
        case unsupported
    }

    /// Forward points from the first endpoint to the second, regardless of row order.
    enum Direction {
        case forward, reverse
    }

    struct Example {
        let first: String
        let second: String
        let kind: Kind
        var direction: Direction? = nil
    }

    enum Mark {
        case solid, brokenWithRelay, dotted, enclosure
    }

    struct Row {
        let kind: Kind
        let mark: Mark
        let direction: Direction?
        let text: String
        var accessibilityLabel: String { text }

        init?(_ example: Example) {
            kind = example.kind
            let first = example.first
            let second = example.second
            let (source, destination) = example.direction == .reverse ? (second, first) : (first, second)

            switch example.kind {
            case .direct:
                mark = .solid
                direction = example.direction
                text = direction == nil
                    ? "Direct projection between \(first) and \(second). Direction unspecified."
                    : "Direct projection from \(source) to \(destination)."
            case .indirect(let relay):
                mark = .brokenWithRelay
                direction = example.direction
                text = direction == nil
                    ? "Indirect route between \(first) and \(second) via \(relay). Direction unspecified."
                    : "Indirect route from \(source) via \(relay) to \(destination)."
            case .association:
                mark = .dotted
                direction = nil
                text = "Functional association between \(first) and \(second)."
            case .containment:
                mark = .enclosure
                direction = nil
                text = "\(first) is within \(second)."
            case .unsupported:
                return nil
            }
        }
    }

    let rows: [Row]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(examples: [Example]) {
        rows = examples.compactMap(Row.init)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))

        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                layout {
                    sample(for: row)
                        .accessibilityHidden(true)
                    Text(verbatim: row.text)
                        .font(.body)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: row.accessibilityLabel))
            }
        }
    }

    private func sample(for row: Row) -> some View {
        Canvas { context, _ in
            let line = Path { path in
                path.move(to: CGPoint(x: 3, y: 12))
                path.addLine(to: CGPoint(x: 61, y: 12))
            }
            let node = Path(ellipseIn: CGRect(x: 27, y: 7, width: 10, height: 10))
            switch row.mark {
            case .solid:
                context.stroke(line, with: .foreground, lineWidth: 2)
            case .brokenWithRelay:
                var segments = Path()
                for x: CGFloat in [3, 39] {
                    segments.move(to: CGPoint(x: x, y: 12))
                    segments.addLine(to: CGPoint(x: x + 22, y: 12))
                }
                context.stroke(segments, with: .foreground, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                context.stroke(node, with: .foreground, lineWidth: 2)
            case .dotted:
                context.stroke(line, with: .foreground, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0, 6]))
            case .enclosure:
                let box = Path(roundedRect: CGRect(x: 15, y: 2, width: 34, height: 20), cornerRadius: 5)
                context.stroke(box, with: .foreground, lineWidth: 2)
                context.fill(node, with: .foreground)
            }

            if let direction = row.direction {
                let tip: CGFloat = direction == .forward ? 61 : 3
                let base: CGFloat = direction == .forward ? 52 : 12
                let arrow = Path { path in
                    path.move(to: CGPoint(x: base, y: 6))
                    path.addLine(to: CGPoint(x: tip, y: 12))
                    path.addLine(to: CGPoint(x: base, y: 18))
                }
                context.stroke(arrow, with: .foreground, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
        .frame(width: 64, height: 24)
        .environment(\.layoutDirection, .leftToRight)
    }
}
