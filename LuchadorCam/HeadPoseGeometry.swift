import Foundation
import simd

struct HeadPoseAngles: Sendable {
    let roll: Float
    let yaw: Float
    let pitch: Float

    init?(roll: Double?, yaw: Double?, pitch: Double?) {
        guard let roll, let yaw, let pitch,
            roll.isFinite, yaw.isFinite, pitch.isFinite,
            abs(roll) <= .pi, abs(yaw) < .pi / 2, abs(pitch) <= .pi / 2 else { return nil }
        self.roll = Float(roll)
        self.yaw = Float(yaw)
        self.pitch = Float(pitch)
    }

    // Model coordinates: +X image-right, +Y up, +Z toward the viewer.
    // Positive pitch nods down. The yaw sign/order still needs live evaluation.
    var rotation: simd_float3x3 {
        let rollRotation = simd_quatf(angle: roll, axis: [0, 0, 1])
        let yawRotation = simd_quatf(angle: yaw, axis: [0, 1, 0])
        let pitchRotation = simd_quatf(angle: pitch, axis: [1, 0, 0])
        return simd_float3x3(rollRotation * yawRotation * pitchRotation)
    }
}

enum HeadPoseGeometry {
    // Temporary fitting mode. Disable before evaluating the opaque model.
    #if DEBUG
    static let isFitting = ProcessInfo.processInfo.environment["LUCHA_FIT"] == "1"
    #else
    static let isFitting = false
    #endif
    static let maskEyeSpacingMeters: Float = 0.064

    static func isReflected(_ matrix: simd_float4x4) -> Bool? {
        let determinant = simd_determinant(matrix)
        guard determinant.isFinite, determinant != 0 else { return nil }
        return determinant < 0
    }

    // Virtual eye anchors, independent of the dimensions of the cutouts.
    static let imageLeftEye = SIMD3<Float>(-0.5, 0, 0)
    static let imageRightEye = SIMD3<Float>(0.5, 0, 0)
    static let nose = SIMD3<Float>(0, -0.45, 0.35)

    // Fit translation and a single scale in unmirrored image pixels. Do not fit
    // rotation to the eye line: its residual must remain visible for evaluation.
    static func imageTransform(
        angles: HeadPoseAngles, firstEye: CGPoint, secondEye: CGPoint, imageSize: CGSize
    ) -> simd_float4x4? {
        guard valid(imageSize), finite(firstEye), finite(secondEye),
            (0...1).contains(firstEye.x), (0...1).contains(firstEye.y),
            (0...1).contains(secondEye.x), (0...1).contains(secondEye.y) else { return nil }
        let left = firstEye.x <= secondEye.x ? firstEye : secondEye
        let right = firstEye.x <= secondEye.x ? secondEye : firstEye
        let start = SIMD2<Float>(Float(left.x * imageSize.width), Float(left.y * imageSize.height))
        let end = SIMD2<Float>(Float(right.x * imageSize.width), Float(right.y * imageSize.height))
        let distance = simd_length(end - start)
        let rotation = angles.rotation
        let projectedEyeAxis = rotation * (imageRightEye - imageLeftEye)
        let foreshortening = simd_length(SIMD2<Float>(projectedEyeAxis.x, projectedEyeAxis.y))
        // Near-profile scale is ill-conditioned; hiding is preferable to a huge proxy.
        guard distance.isFinite, distance > 1, foreshortening > 0.25 else { return nil }
        let scale = distance / foreshortening
        let midpoint = (start + end) / 2
        return simd_float4x4(
            SIMD4<Float>(rotation.columns.0 * scale, 0),
            SIMD4<Float>(rotation.columns.1 * scale, 0),
            SIMD4<Float>(rotation.columns.2 * scale, 0),
            SIMD4<Float>(midpoint.x, midpoint.y, 0, 1)
        )
    }

    // The three preview points come from AVFoundation conversion APIs, so crop,
    // mirroring and rotation use the same mapping as the existing PNG overlay.
    // RealityKit's orthographic scale is the half-height of its world viewport.
    static func viewportTransform(
        imageSize: CGSize, viewSize: CGSize, origin: CGPoint, unitX: CGPoint, unitY: CGPoint
    ) -> simd_float4x4? {
        guard valid(imageSize), valid(viewSize), finite(origin), finite(unitX), finite(unitY) else { return nil }
        let factor = 2 / Float(viewSize.height)
        let axisX = SIMD2<Float>(Float(unitX.x - origin.x), Float(origin.y - unitX.y))
            / Float(imageSize.width) * factor
        let axisY = SIMD2<Float>(Float(unitY.x - origin.x), Float(origin.y - unitY.y))
            / Float(imageSize.height) * factor
        let depthScale = simd_length(axisX)
        guard depthScale.isFinite, depthScale > 0,
            simd_length(axisY).isFinite, simd_length(axisY) > 0 else { return nil }
        return simd_float4x4(
            SIMD4<Float>(axisX.x, axisX.y, 0, 0),
            SIMD4<Float>(axisY.x, axisY.y, 0, 0),
            SIMD4<Float>(0, 0, depthScale, 0),
            SIMD4<Float>(
                (Float(origin.x) - Float(viewSize.width) / 2) * factor,
                (Float(viewSize.height) / 2 - Float(origin.y)) * factor, 0, 1
            )
        )
    }

    private static func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
            && Float(size.width).isFinite && Float(size.height).isFinite
    }

    private static func finite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite && Float(point.x).isFinite && Float(point.y).isFinite
    }
}
