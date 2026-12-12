/// Holds the first plane separately from the committed clip until it moves inward.
struct SliceEntryState {
    private(set) var proposal: (axis: ClipAxis, state: ClipAxisState)?
    private var isOpen = false

    mutating func open(camera: BrainCameraState, clip: ClipPlaneState) {
        guard !isOpen else { return }
        // Even an active cut or an unresolved camera counts as this opening.
        isOpen = true
        guard !clip.hasActiveClip else { return }
        proposal = NearestSliceFace.resolve(camera: camera, clip: clip)
    }

    mutating func commit(positionMm: Float, into clip: inout ClipPlaneState) -> Bool {
        guard let proposal, !clip.hasActiveClip, positionMm.isFinite else { return false }

        var plane = proposal.state
        let inward = plane.flipDirection ? positionMm > plane.positionMm : positionMm < plane.positionMm
        guard inward else { return false }

        plane.positionMm = positionMm
        switch proposal.axis {
        case .sagittal:
            guard clip.sagittalRangeMm.contains(positionMm) else { return false }
            clip.sagittal = plane
        case .coronal:
            guard clip.coronalRangeMm.contains(positionMm) else { return false }
            clip.coronal = plane
        case .axial:
            guard clip.axialRangeMm.contains(positionMm) else { return false }
            clip.axial = plane
        }
        self.proposal = nil
        return true
    }

    mutating func dismiss() {
        proposal = nil
        isOpen = false
    }
}
