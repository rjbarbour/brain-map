struct WholeBrainFraming: Sendable {
    private static let target = 1.5

    let multiplier: Double
    var constrained: Bool { multiplier < Self.target }

    /// All distances are points in the unobstructed viewport. Supply the complete,
    /// unclipped 1× projection at the current orientation (22° on the shorter axis),
    /// measured from the optical centre with positive x right and positive y down.
    static func resolve(
        width: Double, height: Double,
        minX: Double, maxX: Double, minY: Double, maxY: Double,
        margin: Double
    ) -> WholeBrainFraming? {
        guard width.isFinite, height.isFinite, margin.isFinite, margin >= 0,
              minX.isFinite, maxX.isFinite, minX < maxX,
              minY.isFinite, maxY.isFinite, minY < maxY else { return nil }

        let halfWidth = width / 2 - margin
        let halfHeight = height / 2 - margin
        guard halfWidth > 0, halfHeight > 0 else { return nil }

        // Scaling about the optical centre must leave room for the farther edge on each axis.
        let xLimit = halfWidth / max(abs(minX), abs(maxX))
        let yLimit = halfHeight / max(abs(minY), abs(maxY))
        let multiplier = min(target, xLimit, yLimit)
        guard multiplier.isFinite, multiplier > 0 else { return nil }
        return WholeBrainFraming(multiplier: multiplier)
    }
}
