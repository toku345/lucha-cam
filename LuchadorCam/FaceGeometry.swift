import Foundation

enum FaceGeometry {
    // Vision landmarks are face-local, normalized, with a lower-left origin.
    static func eyeCenter(_ points: [CGPoint], in face: CGRect) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        let sum = points.reduce(CGPoint.zero) {
            CGPoint(x: $0.x + $1.x, y: $0.y + $1.y)
        }
        let count = CGFloat(points.count)
        return CGPoint(
            x: face.minX + sum.x / count * face.width,
            y: face.minY + sum.y / count * face.height
        )
    }

    // Only for .up Vision input from an unrotated, unmirrored capture buffer.
    // Capture-device / metadata coordinates use the unrotated image's top-left.
    static func capturePoint(fromVision point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: 1 - point.y)
    }

    static func metadataRect(fromVision rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}

struct FitMeasurements: Sendable {
    let contour: [CGPoint]
    let nose: CGPoint?
    let mouth: CGPoint?
    let chin: CGPoint?
    let eyeToNose: CGFloat?
    let noseToMouth: CGFloat?
    let mouthToChin: CGFloat?
    let eyeToChin: CGFloat?

    init?(
        firstEye: CGPoint?, secondEye: CGPoint?, face: CGRect, imageSize: CGSize,
        nosePoints: [CGPoint], lips: [CGPoint], jaw: [CGPoint]
    ) {
        func valid(_ point: CGPoint) -> Bool {
            (0...1).contains(point.x) && (0...1).contains(point.y)
        }
        guard let firstEye, let secondEye, valid(firstEye), valid(secondEye),
            imageSize.width > 0, imageSize.height > 0,
            face.width > 0, face.height > 0, !face.isInfinite else { return nil }

        let left = firstEye.x < secondEye.x ? firstEye : secondEye
        let right = firstEye.x < secondEye.x ? secondEye : firstEye
        let deltaX = (right.x - left.x) * imageSize.width
        let deltaY = (right.y - left.y) * imageSize.height
        let squared = deltaX * deltaX + deltaY * deltaY
        guard squared.isFinite, squared > 1, deltaX > 0 else { return nil }

        // Project onto the downward normal of the eye line in pixels, in eye-spacing units.
        func depth(_ point: CGPoint) -> CGFloat {
            let offsetX = (point.x - left.x) * imageSize.width
            let offsetY = (point.y - left.y) * imageSize.height
            return (deltaY * offsetX - deltaX * offsetY) / squared
        }

        func points(_ region: [CGPoint]) -> [CGPoint] {
            let mapped = region.map {
                CGPoint(x: face.minX + $0.x * face.width, y: face.minY + $0.y * face.height)
            }
            return mapped.allSatisfy(valid) ? mapped : []
        }

        func lowest(_ region: [CGPoint]) -> CGPoint? {
            region.max { depth($0) < depth($1) }
        }

        func gap(_ top: CGPoint?, _ bottom: CGPoint?) -> CGFloat? {
            guard let top, let bottom else { return nil }
            let distance = depth(bottom) - depth(top)
            return distance.isFinite && distance > 0 ? distance : nil
        }

        contour = points(jaw)
        chin = lowest(contour)
        nose = lowest(points(nosePoints))
        mouth = points(lips).isEmpty ? nil : FaceGeometry.eyeCenter(lips, in: face)
        eyeToNose = gap(left, nose)
        noseToMouth = gap(nose, mouth)
        mouthToChin = gap(mouth, chin)
        eyeToChin = gap(left, chin)
    }
}
