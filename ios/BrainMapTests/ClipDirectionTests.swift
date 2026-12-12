import XCTest
@testable import BrainMap

final class ClipDirectionTests: XCTestCase {
    func testIncreasingDirectionAndRetainedSideMatchSinglePlaneFlags() {
        let cases: [(
            axis: ClipAxis, state: WritableKeyPath<ClipPlaneState, ClipAxisState>,
            title: String, increasingDirection: String, positiveMm: SIMD3<Float>,
            lowSide: String, highSide: String, lowFlag: Float, highFlag: Float
        )] = [
            (.sagittal, \.sagittal, "Sagittal (L–R)", "Left to right", [1, 0, 0],
             "Keeps left of plane", "Keeps right of plane", 2, 1),
            (.coronal, \.coronal, "Coronal (P–A)", "Posterior to anterior", [0, 1, 0],
             "Keeps back of plane", "Keeps front of plane", 16, 32),
            (.axial, \.axial, "Axial (I–S)", "Inferior to superior", [0, 0, 1],
             "Keeps bottom of plane", "Keeps top of plane", 4, 8)
        ]

        for row in cases {
            var clip = ClipPlaneState()
            for flipped in [false, true] {
                let side = flipped ? row.highSide : row.lowSide
                clip[keyPath: row.state] = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: flipped)
                XCTAssertEqual(row.axis.title, row.title, side)
                XCTAssertEqual(row.axis.increasingDirection, row.increasingDirection, side)
                XCTAssertEqual(row.axis.retainedSide(for: clip[keyPath: row.state]), side)

                let uniform = clip.shaderUniform
                XCTAssertEqual(uniform.w, flipped ? row.highFlag : row.lowFlag, side)
                XCTAssertEqual(retains(-row.positiveMm, uniform), !flipped, "\(side) at −1 mm")
                XCTAssertTrue(retains(.zero, uniform), "\(side) at the threshold")
                XCTAssertEqual(retains(row.positiveMm, uniform), flipped, "\(side) at +1 mm")

                clip[keyPath: row.state].isEnabled = false
                XCTAssertEqual(row.axis.retainedSide(for: clip[keyPath: row.state]), "Off", side)
                XCTAssertEqual(clip.shaderUniform.w, 0, side)
            }
        }
    }

    // Model clipBrain's strict discard comparisons in RealityKit coordinates.
    private func retains(_ mniMm: SIMD3<Float>, _ uniform: SIMD4<Float>) -> Bool {
        let point = AtlasManifest.mniMmToRealityKitMeters(mniMm)
        let flags = Int(uniform.w.rounded())
        for axis in 0..<3 {
            let mode = (flags >> (2 * axis)) & 3
            if mode == 1 && point[axis] > uniform[axis] { return false }
            if mode == 2 && point[axis] < uniform[axis] { return false }
        }
        return true
    }

    func testFlippingAllPlanesChangesFlagsWithoutMovingSlidersOrEndpoints() {
        var clip = ClipPlaneState()
        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -12)
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: 8)
        clip.axial = ClipAxisState(isEnabled: true, positionMm: 3.5)
        let initial = clip
        XCTAssertEqual(clip.shaderUniform.w, 22)

        clip.sagittal.flipDirection.toggle()
        clip.coronal.flipDirection.toggle()
        clip.axial.flipDirection.toggle()
        var expected = initial.shaderUniform
        expected.w = 41
        XCTAssertEqual(clip.shaderUniform, expected)
        XCTAssertEqual(clip.sagittal.positionMm, initial.sagittal.positionMm)
        XCTAssertEqual(clip.coronal.positionMm, initial.coronal.positionMm)
        XCTAssertEqual(clip.axial.positionMm, initial.axial.positionMm)
        XCTAssertEqual(clip.sagittalRangeMm, initial.sagittalRangeMm)
        XCTAssertEqual(clip.coronalRangeMm, initial.coronalRangeMm)
        XCTAssertEqual(clip.axialRangeMm, initial.axialRangeMm)
        XCTAssertEqual(ClipAxis.sagittal.retainedSide(for: clip.sagittal), "Keeps right of plane")
        XCTAssertEqual(ClipAxis.coronal.retainedSide(for: clip.coronal), "Keeps front of plane")
        XCTAssertEqual(ClipAxis.axial.retainedSide(for: clip.axial), "Keeps top of plane")
    }

    func testResetClearsFlipsAndRestoresMidpointsOfCurrentBounds() {
        let custom = AtlasBoundsMniMm(min: [-10, -30, -20], max: [20, 10, 24])
        let cases: [(AtlasBoundsMniMm, SIMD3<Float>)] = [
            (ClipPlaneState.defaultBounds, [0, -17.5, 7.5]),
            (custom, [5, -10, 2])
        ]
        for (bounds, center) in cases {
            var clip = ClipPlaneState()
            clip.updateBounds(bounds)
            let flipped = ClipAxisState(isEnabled: true, positionMm: 1, flipDirection: true)
            clip.sagittal = flipped
            clip.coronal = flipped
            clip.axial = flipped

            clip.reset()
            XCTAssertEqual(clip.boundsMniMm, bounds)
            XCTAssertEqual(clip.sagittal, ClipAxisState(positionMm: center.x))
            XCTAssertEqual(clip.coronal, ClipAxisState(positionMm: center.y))
            XCTAssertEqual(clip.axial, ClipAxisState(positionMm: center.z))
            XCTAssertEqual(clip.shaderUniform.w, 0)
        }
    }
}
