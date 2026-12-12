import XCTest
@testable import BrainMap

final class SliceEntryStateTests: XCTestCase {
    private let uncut = ClipPlaneState(boundsMniMm: AtlasBoundsMniMm(
        min: [-72, -113, -64], max: [90, 83, 92]
    ))
    private let left = BrainCameraState(preset: .left)
    private let front = BrainCameraState(preset: .front)

    private func assertPreview(
        _ entry: SliceEntryState, _ axis: ClipAxis, _ mm: Float, flipped: Bool,
        clip: ClipPlaneState, original: ClipPlaneState,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(entry.proposal?.axis, axis, file: file, line: line)
        XCTAssertEqual(entry.proposal?.state, ClipAxisState(
            isEnabled: true, positionMm: mm, flipDirection: flipped
        ), file: file, line: line)
        XCTAssertEqual(clip, original, file: file, line: line)
        XCTAssertFalse(clip.hasActiveClip, file: file, line: line)
        XCTAssertEqual(clip.shaderUniform.w, 0, file: file, line: line)
    }

    func testCaptureOnceUntilDismissThenAdvanceFromFront() {
        var entry = SliceEntryState()
        var clip = uncut
        XCTAssertNil(entry.proposal)
        XCTAssertFalse(entry.commit(positionMm: -71, into: &clip))
        entry.open(camera: left, clip: clip)
        assertPreview(entry, .sagittal, -72, flipped: true, clip: clip, original: uncut)
        entry.open(camera: front, clip: clip)
        assertPreview(entry, .sagittal, -72, flipped: true, clip: clip, original: uncut)

        entry.dismiss()
        XCTAssertNil(entry.proposal)
        XCTAssertFalse(entry.commit(positionMm: -71, into: &clip))
        XCTAssertEqual(clip, uncut)
        entry.open(camera: front, clip: clip)
        assertPreview(entry, .coronal, 83, flipped: false, clip: clip, original: uncut)
        XCTAssertFalse(entry.commit(positionMm: 83, into: &clip))
        assertPreview(entry, .coronal, 83, flipped: false, clip: clip, original: uncut)

        XCTAssertTrue(entry.commit(positionMm: 82, into: &clip))
        var expected = uncut
        expected.coronal = ClipAxisState(isEnabled: true, positionMm: 82, flipDirection: false)
        XCTAssertEqual(clip, expected)
        XCTAssertEqual(clip.shaderUniform.w, 16)
        XCTAssertNil(entry.proposal)
        XCTAssertFalse(entry.commit(positionMm: 81, into: &clip))
        XCTAssertEqual(clip, expected)
    }

    func testLeftCutSurvivesReopeningUntilExternalReset() {
        var entry = SliceEntryState()
        var clip = uncut
        clip.coronal = ClipAxisState(positionMm: -24, flipDirection: true)
        clip.axial = ClipAxisState(positionMm: 17.5)
        var expected = clip
        entry.open(camera: left, clip: clip)
        assertPreview(entry, .sagittal, -72, flipped: true, clip: clip, original: expected)
        for invalid: Float in [-72, -73, 91] {
            XCTAssertFalse(entry.commit(positionMm: invalid, into: &clip))
            XCTAssertEqual(clip, expected)
        }
        XCTAssertTrue(entry.commit(positionMm: -71, into: &clip))
        expected.sagittal = ClipAxisState(isEnabled: true, positionMm: -71, flipDirection: true)
        XCTAssertEqual(clip, expected)
        XCTAssertEqual(clip.shaderUniform.w, 1)
        XCTAssertNil(entry.proposal)

        entry.dismiss()
        entry.open(camera: front, clip: clip)
        XCTAssertNil(entry.proposal)
        XCTAssertFalse(entry.commit(positionMm: 82, into: &clip))
        XCTAssertEqual(clip, expected)

        entry.dismiss()
        clip.reset()
        let reset = clip
        entry.open(camera: BrainCameraState(preset: .top), clip: clip)
        assertPreview(entry, .axial, 92, flipped: false, clip: clip, original: reset)
    }

    func testInvalidInputLeavesFrontProposalUsableForFractionalAdvance() {
        var entry = SliceEntryState()
        var clip = uncut
        entry.open(camera: front, clip: clip)
        for invalid in [Float.nan, .infinity, -.infinity, 84, -114] {
            XCTAssertFalse(entry.commit(positionMm: invalid, into: &clip))
            assertPreview(entry, .coronal, 83, flipped: false, clip: clip, original: uncut)
        }
        XCTAssertTrue(entry.commit(positionMm: 82.5, into: &clip))
        var expected = uncut
        expected.coronal = ClipAxisState(isEnabled: true, positionMm: 82.5, flipDirection: false)
        XCTAssertEqual(clip, expected)
        XCTAssertNil(entry.proposal)
    }

    func testExternalCutBlocksStaleProposal() {
        var entry = SliceEntryState()
        var clip = uncut
        entry.open(camera: front, clip: clip)
        assertPreview(entry, .coronal, 83, flipped: false, clip: clip, original: uncut)
        clip.axial = ClipAxisState(isEnabled: true, positionMm: 23, flipDirection: true)
        let external = clip
        XCTAssertFalse(entry.commit(positionMm: 82, into: &clip))
        XCTAssertEqual(clip, external)
    }

    func testUnresolvedCameraCannotRecaptureUntilDismissed() {
        var entry = SliceEntryState()
        var clip = uncut
        var invalid = front
        invalid.yaw = .nan
        entry.open(camera: invalid, clip: clip)
        XCTAssertNil(entry.proposal)
        entry.open(camera: front, clip: clip)
        XCTAssertNil(entry.proposal)
        XCTAssertFalse(entry.commit(positionMm: 82, into: &clip))
        XCTAssertEqual(clip, uncut)
        entry.dismiss()
        entry.open(camera: front, clip: clip)
        assertPreview(entry, .coronal, 83, flipped: false, clip: clip, original: uncut)
    }
}
