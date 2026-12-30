import Vision

// Owned by FaceDetector's serial queue. The same pipeline can analyze local
// recordings without capture hardware; only Vision execution is replaceable.
final class FaceObservationPipeline {
    struct Result {
        let face: VNFaceObservation
        let pose: HeadPoseAssessment
    }

    typealias RectangleOperation = (VNImageRequestHandler, VNDetectFaceRectanglesRequest) throws -> [VNFaceObservation]
    typealias LandmarkOperation = (VNImageRequestHandler, VNDetectFaceLandmarksRequest) throws -> [VNFaceObservation]

    private let rectangles = VNDetectFaceRectanglesRequest()
    private let landmarks = VNDetectFaceLandmarksRequest()
    private let detectRectangles: RectangleOperation
    private let detectLandmarks: LandmarkOperation

    init(
        detectRectangles: @escaping RectangleOperation = { handler, request in
            try handler.perform([request])
            return request.results ?? []
        },
        detectLandmarks: @escaping LandmarkOperation = { handler, request in
            try handler.perform([request])
            return request.results ?? []
        }
    ) {
        self.detectRectangles = detectRectangles
        self.detectLandmarks = detectLandmarks
        // Rectangle revision 3 explicitly computes pitch as well as roll/yaw.
        // Landmark detection alone can internally use an older face detector.
        rectangles.revision = VNDetectFaceRectanglesRequestRevision3
        landmarks.revision = VNDetectFaceLandmarksRequestRevision3
    }

    func detect(in handler: VNImageRequestHandler) throws -> Result? {
        landmarks.inputFaceObservations = nil
        defer { landmarks.inputFaceObservations = nil }
        guard let face = try detectRectangles(handler, rectangles).max(by: {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }) else { return nil }
        landmarks.inputFaceObservations = [face]
        guard let detailedFace = try detectLandmarks(handler, landmarks).first else { return nil }
        return Result(
            face: detailedFace,
            pose: HeadPoseAssessment(
                roll: face.roll?.doubleValue, yaw: face.yaw?.doubleValue, pitch: face.pitch?.doubleValue
            )
        )
    }
}
