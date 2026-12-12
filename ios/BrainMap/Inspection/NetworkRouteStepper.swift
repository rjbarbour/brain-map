/// Traverses a reviewed route without changing the authored direction of its relationships.
struct NetworkRouteStepper<Node, Relationship> {
    private let nodes: [Node]
    private let relationships: [Relationship]
    private(set) var index: Int

    init?(nodes: [Node], relationships: [Relationship], startingIndex: Int) {
        guard nodes.indices.contains(startingIndex),
              relationships.count == nodes.count - 1 else { return nil }

        self.nodes = nodes
        self.relationships = relationships
        self.index = startingIndex
    }

    var current: Node { nodes[index] }
    var canAdvance: Bool { index < relationships.count }
    var canRetreat: Bool { index > 0 }

    mutating func advance() -> (destination: Node, relationship: Relationship)? {
        guard canAdvance else { return nil }
        let relationship = relationships[index]
        index += 1
        return (current, relationship)
    }

    mutating func retreat() -> (destination: Node, relationship: Relationship)? {
        guard canRetreat else { return nil }
        index -= 1
        return (current, relationships[index])
    }
}
