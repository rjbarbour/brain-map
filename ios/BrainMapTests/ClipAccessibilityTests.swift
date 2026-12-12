import XCTest
@testable import BrainMap

final class ClipAccessibilityTests: XCTestCase {
    func testSliderLabelsIdentifyEachAnatomicalAxis() {
        XCTAssertEqual(ClipAxis.sagittal.accessibilityLabel, "Sagittal position")
        XCTAssertEqual(ClipAxis.coronal.accessibilityLabel, "Coronal position")
        XCTAssertEqual(ClipAxis.axial.accessibilityLabel, "Axial position")
    }

    func testVisibleAndSpokenPositionsUseTheSameSignedMillimetres() {
        let cases: [(Float, String, String)] = [
            (-12, "-12 mm", "minus 12 millimetres"),
            (0, "0 mm", "0 millimetres"),
            (8, "+8 mm", "plus 8 millimetres"),
            (-12.5, "-13 mm", "minus 13 millimetres"),
            (8.5, "+9 mm", "plus 9 millimetres"),
            (-0.5, "-1 mm", "minus 1 millimetre"),
            (1.49, "+1 mm", "plus 1 millimetre"),
            (-0.49, "0 mm", "0 millimetres"),
            (-0.0, "0 mm", "0 millimetres"),
            (0.49, "0 mm", "0 millimetres")
        ]

        for (position, visible, spoken) in cases {
            let text = ClipPositionText(positionMm: position)
            XCTAssertEqual(text.visible, visible, "Input \(position) mm")
            XCTAssertEqual(text.spoken, spoken, "Input \(position) mm")
        }
    }

    func testCoronalReadoutFollowsAdjustmentDisableAndReset() {
        var clip = ClipPlaneState()
        var readout: ClipPositionText { ClipPositionText(positionMm: clip.coronal.positionMm) }

        clip.coronal.isEnabled = true
        XCTAssertEqual(readout.spoken, "0 millimetres")
        clip.coronal.positionMm = 7.8
        XCTAssertEqual(readout.spoken, "plus 8 millimetres")
        clip.coronal.isEnabled = false
        XCTAssertEqual(readout.spoken, "plus 8 millimetres")

        clip.reset()
        XCTAssertFalse(clip.coronal.isEnabled)
        // The default coronal range is asymmetric, with a midpoint of -17.5 mm.
        XCTAssertEqual(readout.visible, "-18 mm")
        XCTAssertEqual(readout.spoken, "minus 18 millimetres")
    }
}
