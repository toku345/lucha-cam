import Vision
import XCTest

final class FaceObservationPipelineTests: XCTestCase {
    private enum ProbeError: Error { case failed }

    func testLargestFaceSuppliesPoseAndLandmarkInput() throws {
        let small = face(size: 0.1, pitch: 0.1)
        let large = face(size: 0.5, pitch: 0.3)
        let detailed = face(size: 0.45, pitch: nil)
        let handler = VNImageRequestHandler(data: Data())
        var order: [String] = []
        var capturedRequest: VNDetectFaceLandmarksRequest?
        let pipeline = FaceObservationPipeline(
            detectRectangles: { receivedHandler, request in
                XCTAssertTrue(receivedHandler === handler)
                XCTAssertEqual(request.revision, VNDetectFaceRectanglesRequestRevision3)
                order.append("rectangles")
                return [small, large]
            },
            detectLandmarks: { receivedHandler, request in
                XCTAssertTrue(receivedHandler === handler)
                XCTAssertEqual(request.revision, VNDetectFaceLandmarksRequestRevision3)
                XCTAssertEqual(request.inputFaceObservations?.count, 1)
                XCTAssertTrue(request.inputFaceObservations?.first === large)
                capturedRequest = request
                order.append("landmarks")
                return [detailed]
            }
        )
        let result = try XCTUnwrap(pipeline.detect(in: handler))
        XCTAssertEqual(order, ["rectangles", "landmarks"])
        XCTAssertTrue(result.face === detailed)
        XCTAssertEqual(try XCTUnwrap(result.pose.angles).pitch, 0.3, accuracy: 0.0001)
        XCTAssertNil(capturedRequest?.inputFaceObservations)
    }

    func testNoFaceDoesNotRunLandmarksOrReusePreviousResult() throws {
        var faces = [face(size: 0.5, pitch: 0)]
        var calls = 0
        let pipeline = FaceObservationPipeline(
            detectRectangles: { _, _ in faces },
            detectLandmarks: { _, request in
                calls += 1
                return request.inputFaceObservations ?? []
            }
        )
        let handler = VNImageRequestHandler(data: Data())
        XCTAssertNotNil(try pipeline.detect(in: handler))
        faces = []
        XCTAssertNil(try pipeline.detect(in: handler))
        XCTAssertEqual(calls, 1)
    }

    func testEmptyLandmarksAndErrorsClearInputAndRecover() throws {
        let selected = face(size: 0.5, pitch: 0)
        var step = 0
        var capturedRequest: VNDetectFaceLandmarksRequest?
        let pipeline = FaceObservationPipeline(
            detectRectangles: { _, _ in
                if step == 3 { throw ProbeError.failed }
                return [selected]
            },
            detectLandmarks: { _, request in
                capturedRequest = request
                if step == 1 { return [] }
                if step == 2 { throw ProbeError.failed }
                return request.inputFaceObservations ?? []
            }
        )
        let handler = VNImageRequestHandler(data: Data())
        XCTAssertNotNil(try pipeline.detect(in: handler))
        step = 1
        XCTAssertNil(try pipeline.detect(in: handler))
        XCTAssertNil(capturedRequest?.inputFaceObservations)
        step = 2
        XCTAssertThrowsError(try pipeline.detect(in: handler))
        XCTAssertNil(capturedRequest?.inputFaceObservations)
        step = 3
        XCTAssertThrowsError(try pipeline.detect(in: handler))
        XCTAssertNil(capturedRequest?.inputFaceObservations)
        step = 4
        XCTAssertNotNil(try pipeline.detect(in: handler))
    }

    private func face(size: CGFloat, pitch: NSNumber?) -> VNFaceObservation {
        VNFaceObservation(
            requestRevision: VNDetectFaceRectanglesRequestRevision3,
            boundingBox: CGRect(x: 0.1, y: 0.1, width: size, height: size),
            roll: 0, yaw: 0, pitch: pitch
        )
    }
}
