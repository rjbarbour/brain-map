import CoreGraphics

/// All geometry uses logical points from the workspace's top left, with Y increasing down.
enum ExteriorLabelPlacement {
    struct Sample {
        let point: CGPoint
        let enabled: Bool
        let retained: Bool
        let inIsolationScope: Bool
        let visibleSurfaceID: String?
        let pickerID: String?
    }

    struct Record {
        let id: String
        let size: CGSize
        let samples: [Sample]
    }

    struct Placement: Equatable {
        let id: String
        let sampleIndex: Int
        let rect: CGRect
    }

    /// Give the selection first choice, preserving the caller's order within each group.
    static func resolve(
        workspace: CGRect, exclusions: [CGRect], maximumCount: Int, selectedID: String?,
        enabled: Bool, manifestPresent: Bool, records: [Record]
    ) -> [Placement] {
        guard enabled, manifestPresent, maximumCount > 0 else { return [] }

        let ordered = selectedID.map { selected in
            records.filter { $0.id == selected } + records.filter { $0.id != selected }
        } ?? records
        var placements: [Placement] = []
        var occupied = exclusions
        for record in ordered {
            guard !placements.contains(where: { $0.id == record.id }) else { continue }
            let size = record.size
            guard size.width > 0, size.height > 0,
                  size.width.isFinite, size.height.isFinite else { continue }

            for (index, sample) in record.samples.enumerated() {
                // A solid picker hit can lie behind a nearer translucent surface.
                guard sample.enabled, sample.retained, sample.inIsolationScope,
                      sample.visibleSurfaceID == record.id,
                      sample.pickerID == record.id,
                      sample.point.x.isFinite, sample.point.y.isFinite else { continue }

                let rect = CGRect(
                    x: sample.point.x - size.width / 2, y: sample.point.y - size.height / 2,
                    width: size.width, height: size.height
                )
                guard workspace.contains(rect),
                      occupied.allSatisfy({ rect.intersection($0).isEmpty }) else { continue }

                placements.append(Placement(id: record.id, sampleIndex: index, rect: rect))
                if placements.count == maximumCount { return placements }
                occupied.append(rect)
                break
            }
        }
        return placements
    }
}
