import XCTest
@testable import BrainMap

final class WholeBrainFramingTests: XCTestCase {
    private let accuracy = 1e-9

    @discardableResult
    private func assertFit(
        width: Double = 430, height: Double = 380, margin: Double = 10,
        x: ClosedRange<Double> = -100...100, y: ClosedRange<Double>,
        multiplier: Double, constrained: Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> Double {
        let fit = try XCTUnwrap(WholeBrainFraming.resolve(
            width: width, height: height,
            minX: x.lowerBound, maxX: x.upperBound,
            minY: y.lowerBound, maxY: y.upperBound, margin: margin
        ), file: file, line: line)
        let scale = fit.multiplier
        XCTAssertEqual(scale, multiplier, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(fit.constrained, constrained, file: file, line: line)

        let halfWidth = width / 2 - margin
        let halfHeight = height / 2 - margin
        XCTAssertGreaterThanOrEqual(x.lowerBound * scale, -halfWidth - accuracy, file: file, line: line)
        XCTAssertLessThanOrEqual(x.upperBound * scale, halfWidth + accuracy, file: file, line: line)
        XCTAssertGreaterThanOrEqual(y.lowerBound * scale, -halfHeight - accuracy, file: file, line: line)
        XCTAssertLessThanOrEqual(y.upperBound * scale, halfHeight + accuracy, file: file, line: line)
        return scale
    }

    func testTargetWithRoomAndAtExactFitIsUnconstrained() throws {
        try assertFit(y: -90...110, multiplier: 1.5, constrained: false)
        try assertFit(y: -90...120, multiplier: 1.5, constrained: false)
    }

    func testOneStepBelowTargetIsConstrainedEvenWithZeroMargin() throws {
        let scale = try assertFit(width: 3.0.nextDown, height: 4, margin: 0,
                                  x: 0.5...1, y: -1...1, multiplier: 1.5.nextDown, constrained: true)
        XCTAssertLessThan(scale, 1.5)
    }

    func testInferiorEdgeAndItsMirrorLimitScale() throws {
        let scale = try assertFit(y: -90...150, multiplier: 1.2, constrained: true)
        XCTAssertEqual(150 * scale, 180, accuracy: accuracy)
        try assertFit(y: -150...90, multiplier: 1.2, constrained: true)
        try assertFit(width: 380, height: 430, x: -90...150, y: -100...100,
                      multiplier: 1.2, constrained: true)
    }

    func testLeftEdgeAndItsMirrorLimitScale() throws {
        let scale = try assertFit(width: 782, height: 900, margin: 11,
                                  x: -304...210, y: -200...200, multiplier: 1.25, constrained: true)
        XCTAssertEqual(-304 * scale, -380, accuracy: accuracy)
        try assertFit(width: 782, height: 900, margin: 11, x: -210...304, y: -200...200,
                      multiplier: 1.25, constrained: true)
        try assertFit(width: 900, height: 782, margin: 11, x: -200...200, y: -304...210,
                      multiplier: 1.25, constrained: true)
    }

    func testCanShrinkBelowReferenceSize() throws {
        try assertFit(y: -90...225, multiplier: 0.8, constrained: true)
    }

    func testOriginalViewportAfterTightViewportHasNoDrift() throws {
        let original = try assertFit(y: -90...110, multiplier: 1.5, constrained: false)
        try assertFit(height: 196, y: -90...110, multiplier: 0.8, constrained: true)
        let restored = try assertFit(y: -90...110, multiplier: 1.5, constrained: false)
        XCTAssertEqual(restored, original, accuracy: accuracy)
    }

    private func assertInvalid(
        width: Double = 430, height: Double = 380,
        minX: Double = -100, maxX: Double = 100, minY: Double = -90, maxY: Double = 110,
        margin: Double = 10, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertNil(WholeBrainFraming.resolve(
            width: width, height: height, minX: minX, maxX: maxX,
            minY: minY, maxY: maxY, margin: margin
        ), file: file, line: line)
    }

    func testRejectsNonfiniteValuesInEveryInput() {
        for value in [Double.nan, .infinity, -.infinity] {
            assertInvalid(width: value)
            assertInvalid(height: value)
            assertInvalid(minX: value)
            assertInvalid(maxX: value)
            assertInvalid(minY: value)
            assertInvalid(maxY: value)
            assertInvalid(margin: value)
        }
    }

    func testRejectsNegativeMarginAndExhaustedViewport() {
        assertInvalid(margin: -1)
        for span in [20.0, 19, 0, -1] {
            assertInvalid(width: span)
            assertInvalid(height: span)
        }
    }

    func testRejectsZeroSizeAndReversedBoundsOnEitherAxis() {
        assertInvalid(minX: 100)
        assertInvalid(minX: 101)
        assertInvalid(maxY: -90)
        assertInvalid(maxY: -91)
    }

    func testRejectsScaleThatUnderflowsToZero() {
        assertInvalid(width: .leastNormalMagnitude, maxX: .greatestFiniteMagnitude, margin: 0)
    }
}
