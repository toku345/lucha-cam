import XCTest

final class FaceGeometryTests: XCTestCase {
    func testEyeMeanIsScaledAndOffsetWithinFace() throws {
        let point = try XCTUnwrap(FaceGeometry.eyeCenter(
            [CGPoint(x: 0.2, y: 0.6), CGPoint(x: 0.4, y: 0.8)],
            in: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4)
        ))
        XCTAssertEqual(point.x, 0.25, accuracy: 0.000001)
        XCTAssertEqual(point.y, 0.48, accuracy: 0.000001)
    }

    func testMissingEyeHasNoRepresentativePoint() {
        XCTAssertNil(FaceGeometry.eyeCenter([], in: CGRect(x: 0, y: 0, width: 1, height: 1)))
    }

    func testOriginConversionDoesNotMirrorX() {
        let point = FaceGeometry.capturePoint(fromVision: CGPoint(x: 0.2, y: 0.7))
        XCTAssertEqual(point.x, 0.2, accuracy: 0.000001)
        XCTAssertEqual(point.y, 0.3, accuracy: 0.000001)
    }

    func testRectangleUsesItsTopEdgeWhenFlippingOrigin() {
        let rect = FaceGeometry.metadataRect(fromVision: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
        XCTAssertEqual(rect.minX, 0.1, accuracy: 0.000001)
        XCTAssertEqual(rect.minY, 0.4, accuracy: 0.000001)
        XCTAssertEqual(rect.width, 0.3, accuracy: 0.000001)
        XCTAssertEqual(rect.height, 0.4, accuracy: 0.000001)
    }
}

final class FitMeasurementsTests: XCTestCase {
    private let face = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
    private let size = CGSize(width: 1000, height: 500)

    func testFaceLocalLandmarksAndProjectedRatios() throws {
        let fit = try XCTUnwrap(FitMeasurements(
            firstEye: CGPoint(x: 0.55, y: 0.65), secondEye: CGPoint(x: 0.45, y: 0.65),
            face: face, imageSize: size,
            nosePoints: [CGPoint(x: 0.5, y: 0.6), CGPoint(x: 0.55, y: 0.7)],
            lips: [CGPoint(x: 0.4, y: 0.45), CGPoint(x: 0.6, y: 0.35)],
            jaw: [CGPoint(x: 0.3, y: 0.4), CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.7, y: 0.4)]
        ))
        XCTAssertEqual(try XCTUnwrap(fit.eyeToNose), 0.5, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(fit.noseToMouth), 0.5, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(fit.mouthToChin), 0.75, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(fit.eyeToChin), 1.75, accuracy: 0.0001)
        XCTAssertEqual(fit.contour.count, 3)
        XCTAssertEqual(fit.chin, CGPoint(x: 0.5, y: 0.3))
    }

    func testTiltedEyeAxisUsesPixelSpaceAndIgnoresMissingRegions() throws {
        // Eye vector (80,60) and downward normal (60,-80) in image pixels.
        let fit = try XCTUnwrap(FitMeasurements(
            firstEye: CGPoint(x: 0.4, y: 0.5), secondEye: CGPoint(x: 0.48, y: 0.62),
            face: CGRect(x: 0, y: 0, width: 1, height: 1), imageSize: size,
            nosePoints: [], lips: [CGPoint(x: CGFloat.nan, y: 0)],
            jaw: [CGPoint(x: 0.4, y: 0.3), CGPoint(x: 0.5, y: 0.4)]
        ))
        XCTAssertEqual(fit.chin, CGPoint(x: 0.5, y: 0.4))
        XCTAssertEqual(try XCTUnwrap(fit.eyeToChin), 1, accuracy: 0.0001)
        XCTAssertNil(fit.eyeToNose)
        XCTAssertNil(fit.noseToMouth)
        XCTAssertNil(fit.mouthToChin)
    }

    func testMissingAndDegenerateEyes() {
        let eye = CGPoint(x: 0.5, y: 0.5)
        for point in [nil, eye, CGPoint(x: CGFloat.infinity, y: 0)] {
            XCTAssertNil(FitMeasurements(
                firstEye: point, secondEye: eye, face: face, imageSize: size,
                nosePoints: [], lips: [], jaw: []
            ))
        }
    }
}
