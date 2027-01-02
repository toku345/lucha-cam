import simd
import XCTest

final class HeadPoseGeometryTests: XCTestCase {
    private let imageSize = CGSize(width: 1280, height: 720)

    func testFrontalFitUsesPixelAspectRatioAndFixedEyeSeparation() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: 0, pitch: 0))
        let matrix = try XCTUnwrap(HeadPoseGeometry.imageTransform(
            angles: angles, firstEye: CGPoint(x: 0.4, y: 0.6), secondEye: CGPoint(x: 0.6, y: 0.6),
            imageSize: imageSize
        ))
        assertPoint(matrix * SIMD4<Float>(HeadPoseGeometry.imageLeftEye, 1), x: 512, y: 432)
        assertPoint(matrix * SIMD4<Float>(HeadPoseGeometry.imageRightEye, 1), x: 768, y: 432)
        XCTAssertEqual(simd_length(matrix.columns.0), simd_length(matrix.columns.1), accuracy: 0.0001)
        XCTAssertEqual(simd_length(matrix.columns.0), simd_length(matrix.columns.2), accuracy: 0.0001)
    }

    func testYawChangesDepthWhileMaintainingMeasuredProjectedEyeSeparation() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: .pi / 3, pitch: 0))
        let matrix = try XCTUnwrap(HeadPoseGeometry.imageTransform(
            angles: angles, firstEye: CGPoint(x: 0.4, y: 0.6), secondEye: CGPoint(x: 0.6, y: 0.6),
            imageSize: imageSize
        ))
        let left = matrix * SIMD4<Float>(HeadPoseGeometry.imageLeftEye, 1)
        let right = matrix * SIMD4<Float>(HeadPoseGeometry.imageRightEye, 1)
        XCTAssertEqual(right.x - left.x, 256, accuracy: 0.0001)
        XCTAssertGreaterThan(left.z, right.z)
        XCTAssertGreaterThan((matrix * SIMD4<Float>(HeadPoseGeometry.nose, 1)).x, 640)
    }

    func testRollResidualIsNotRemovedByFittingEyeLine() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: .pi / 6, yaw: 0, pitch: 0))
        let matrix = try XCTUnwrap(HeadPoseGeometry.imageTransform(
            angles: angles, firstEye: CGPoint(x: 0.4, y: 0.6), secondEye: CGPoint(x: 0.6, y: 0.6),
            imageSize: imageSize
        ))
        let left = matrix * SIMD4<Float>(HeadPoseGeometry.imageLeftEye, 1)
        let right = matrix * SIMD4<Float>(HeadPoseGeometry.imageRightEye, 1)
        XCTAssertGreaterThan(right.y, left.y)
        XCTAssertEqual(hypot(right.x - left.x, right.y - left.y), 256, accuracy: 0.0001)
        assertPoint((left + right) / 2, x: 640, y: 432)
    }

    func testPositivePitchLowersForwardAxis() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: 0, pitch: .pi / 6))
        let forward = angles.rotation * SIMD3<Float>(0, 0, 1)
        XCTAssertLessThan(forward.y, 0)
        XCTAssertGreaterThan(forward.z, 0)
    }

    func testApproachAndTranslationChangeUniformScaleAndPosition() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: 0, pitch: 0))
        let far = try XCTUnwrap(HeadPoseGeometry.imageTransform(
            angles: angles, firstEye: CGPoint(x: 0.45, y: 0.5), secondEye: CGPoint(x: 0.55, y: 0.5),
            imageSize: imageSize
        ))
        let near = try XCTUnwrap(HeadPoseGeometry.imageTransform(
            angles: angles, firstEye: CGPoint(x: 0.5, y: 0.6), secondEye: CGPoint(x: 0.7, y: 0.6),
            imageSize: imageSize
        ))
        XCTAssertEqual(near.columns.0.x / far.columns.0.x, 2, accuracy: 0.0001)
        assertPoint(near.columns.3, x: 768, y: 432)
    }

    func testViewportMappingIncludesCropAndMirror() throws {
        // A 1280x720 image aspect-filled into 640x480 extends beyond both side edges.
        for mirrored in [false, true] {
            let origin = CGPoint(x: mirrored ? 746.666667 : -106.666667, y: 480)
            let unitX = CGPoint(x: mirrored ? -106.666667 : 746.666667, y: 480)
            let unitY = CGPoint(x: origin.x, y: 0)
            let matrix = try XCTUnwrap(HeadPoseGeometry.viewportTransform(
                imageSize: imageSize, viewSize: CGSize(width: 640, height: 480),
                origin: origin, unitX: unitX, unitY: unitY
            ))
            assertPoint(matrix * SIMD4<Float>(640, 360, 0, 1), x: 0, y: 0)
            assertPoint(matrix * SIMD4<Float>(0, 720, 0, 1), x: mirrored ? 1.777778 : -1.777778, y: 1)
            XCTAssertGreaterThan(matrix.columns.2.z, 0)
        }
    }

    func testViewportMappingIncludesRotationAndResize() throws {
        let rotated = try XCTUnwrap(HeadPoseGeometry.viewportTransform(
            imageSize: imageSize, viewSize: CGSize(width: 720, height: 1280),
            origin: .zero, unitX: CGPoint(x: 0, y: 1280), unitY: CGPoint(x: 720, y: 0)
        ))
        assertPoint(rotated * SIMD4<Float>(640, 360, 0, 1), x: 0, y: 0)
        assertPoint(rotated * SIMD4<Float>(1280, 720, 0, 1), x: 0.5625, y: -1)
        let wide = try XCTUnwrap(HeadPoseGeometry.viewportTransform(
            imageSize: imageSize, viewSize: CGSize(width: 1280, height: 720),
            origin: CGPoint(x: 0, y: 720), unitX: CGPoint(x: 1280, y: 720), unitY: .zero
        ))
        assertPoint(wide * SIMD4<Float>(640, 360, 0, 1), x: 0, y: 0)
    }

    func testMissingInvalidAndNearProfilePosesAreRejected() throws {
        XCTAssertNil(HeadPoseAngles(roll: nil, yaw: 0, pitch: 0))
        XCTAssertNil(HeadPoseAngles(roll: 0, yaw: .nan, pitch: 0))
        XCTAssertNil(HeadPoseAngles(roll: 0, yaw: 0, pitch: .infinity))
        XCTAssertNil(HeadPoseAngles(roll: 0, yaw: .pi / 2, pitch: 0))
        let profile = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: .pi * 80 / 180, pitch: 0))
        XCTAssertNil(HeadPoseGeometry.imageTransform(
            angles: profile, firstEye: CGPoint(x: 0.4, y: 0.5), secondEye: CGPoint(x: 0.6, y: 0.5),
            imageSize: imageSize
        ))
    }

    func testInvalidEyesAndViewportDoNotProduceTransforms() throws {
        let angles = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: 0, pitch: 0))
        for point in [CGPoint.zero, CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: 2, y: 0)] {
            XCTAssertNil(HeadPoseGeometry.imageTransform(
                angles: angles, firstEye: point, secondEye: .zero, imageSize: imageSize
            ))
        }
        XCTAssertNil(HeadPoseGeometry.viewportTransform(
            imageSize: imageSize, viewSize: .zero, origin: .zero,
            unitX: CGPoint(x: 1, y: 0), unitY: CGPoint(x: 0, y: 1)
        ))
        XCTAssertNil(HeadPoseGeometry.viewportTransform(
            imageSize: imageSize, viewSize: imageSize, origin: .zero, unitX: .zero, unitY: .zero
        ))
    }

    func testVirtualAnchorsAndObliqueDownScale() throws {
        let spacing = HeadPoseGeometry.maskEyeSpacingMeters
        XCTAssertEqual(0.032 / spacing, 0.5, accuracy: 0.00001)
        for yaw in [-40.0, 0, 40] {
            let angle = yaw * .pi / 180
            let pose = try XCTUnwrap(HeadPoseAngles(roll: 0, yaw: angle, pitch: 20 * .pi / 180))
            let offset = 50 * cos(angle) / imageSize.width
            let matrix = try XCTUnwrap(HeadPoseGeometry.imageTransform(
                angles: pose, firstEye: CGPoint(x: 0.5 - offset, y: 0.5),
                secondEye: CGPoint(x: 0.5 + offset, y: 0.5), imageSize: imageSize
            ))
            XCTAssertEqual(simd_length(matrix.columns.0), 100, accuracy: 0.001)
            XCTAssertEqual(HeadPoseGeometry.isReflected(matrix), false)
            var reflected = matrix
            reflected.columns.0 *= -1
            XCTAssertEqual(HeadPoseGeometry.isReflected(reflected), true)
        }
    }

    func testInvalidOrientationAndRecovery() {
        var matrix = matrix_identity_float4x4
        matrix.columns.0 = .zero
        XCTAssertNil(HeadPoseGeometry.isReflected(matrix))
        matrix.columns.0.x = .nan
        XCTAssertNil(HeadPoseGeometry.isReflected(matrix))
        XCTAssertEqual(HeadPoseGeometry.isReflected(matrix_identity_float4x4), false)
    }

    private func assertPoint(
        _ point: SIMD4<Float>, x expectedX: Float, y expectedY: Float,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(point.x, expectedX, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(point.y, expectedY, accuracy: 0.0001, file: file, line: line)
    }
}
