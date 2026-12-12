import XCTest
@testable import BrainMap

final class CommittedSlicePickingTests: XCTestCase {
    func testRetainedSidesAndPicksThroughFlipAndSecondCut() throws {
        var clip = ClipPlaneState()
        clip.updateBounds(AtlasBoundsMniMm(min: [-72, -113, -64], max: [90, 83, 92]))
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: 82, flipDirection: false)

        // Each row fixes MNI X. Columns sample the front, boundary and back in MNI Y.
        let xs: [Float] = [-1, 0, 1]
        let ys: [Float] = [82.5, 82, 81]
        let extent: Float = 1 / 128

        func check(
            flags: Float, coronal: String, sagittal: String, hits: [[Bool]], line: UInt = #line
        ) throws {
            XCTAssertEqual(clip.shaderUniform.w, flags, line: line)
            XCTAssertEqual(ClipAxis.coronal.retainedSide(for: clip.coronal), coronal, line: line)
            XCTAssertEqual(ClipAxis.sagittal.retainedSide(for: clip.sagittal), sagittal, line: line)
            XCTAssertEqual(clip.coronal.positionMm, 82, line: line)
            let text = ClipPositionText(positionMm: clip.coronal.positionMm)
            XCTAssertEqual(text.visible, "+82 mm", line: line)
            XCTAssertEqual(text.spoken, "plus 82 millimetres", line: line)

            for (row, x) in xs.enumerated() {
                for (column, y) in ys.enumerated() {
                    let q = AtlasManifest.mniMmToRealityKitMeters([x, y, 0])
                    let a = SIMD3<Float>(-extent, -extent, q.z)
                    let b = SIMD3<Float>(extent, -extent, q.z)
                    let c = SIMD3<Float>(0, extent, q.z)
                    let ray = AtlasRay(origin: q + SIMD3<Float>(0, 0, 1), direction: [0, 0, -1])
                    let sample = "MNI (\(x), \(y), 0) mm"
                    _ = try XCTUnwrap(ray.intersection(a, b, c, clip: .zero), sample, line: line)
                    let hit = ray.intersection(a, b, c, clip: clip.shaderUniform) != nil
                    XCTAssertEqual(hit, hits[row][column], sample, line: line)
                }
            }
        }

        try check(flags: 16, coronal: "Keeps back of plane", sagittal: "Off", hits: [
            [false, true, true],
            [false, true, true],
            [false, true, true]
        ])

        clip.coronal.flipDirection.toggle()
        let flippedCoronal = clip.coronal
        try check(flags: 32, coronal: "Keeps front of plane", sagittal: "Off", hits: [
            [true, true, false],
            [true, true, false],
            [true, true, false]
        ])

        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: false)
        XCTAssertEqual(clip.coronal, flippedCoronal)
        try check(flags: 34, coronal: "Keeps front of plane", sagittal: "Keeps left of plane", hits: [
            [true, true, false],
            [true, true, false],
            [false, false, false]
        ])

        clip.sagittal.isEnabled = false
        XCTAssertEqual(clip.coronal, flippedCoronal)
        try check(flags: 32, coronal: "Keeps front of plane", sagittal: "Off", hits: [
            [true, true, false],
            [true, true, false],
            [true, true, false]
        ])
    }
}
