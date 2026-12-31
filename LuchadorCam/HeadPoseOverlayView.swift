import AppKit
import RealityKit

@MainActor
final class HeadPoseOverlayView: ARView {
    private let proxy = Entity()

    required init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        environment.background = .color(.clear)
        let anchor = AnchorEntity(world: .zero)
        let camera = Entity()
        var projection = OrthographicCameraComponent()
        projection.scale = 1
        projection.scaleDirection = .vertical
        projection.near = 0.01
        projection.far = 100
        camera.components.set(projection)
        camera.position = [0, 0, 10]
        anchor.addChild(camera)
        anchor.addChild(proxy)
        scene.addAnchor(anchor)
        makeProxy()
        proxy.isEnabled = false
    }

    required init?(coder decoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func updateTransform(_ matrix: simd_float4x4?) {
        guard let matrix else {
            proxy.isEnabled = false
            return
        }
        proxy.transform = Transform(matrix: matrix)
        proxy.isEnabled = true
    }

    private func makeProxy() {
        // A wire proxy keeps the real face and measured eye markers visible.
        // This is deliberately not a fitted mask or a reusable head asset.
        let center = SIMD3<Float>(0, -0.25, -0.65)
        for plane in 0..<3 {
            for segment in 0..<32 {
                let start = ringPoint(angle: Float(segment) * 2 * .pi / 32, plane: plane) + center
                let end = ringPoint(angle: Float(segment + 1) * 2 * .pi / 32, plane: plane) + center
                addLine(from: start, to: end, color: .white, thickness: 0.012)
            }
        }
        for eye in [HeadPoseGeometry.imageLeftEye, HeadPoseGeometry.imageRightEye] {
            for segment in 0..<16 {
                let first = Float(segment) * 2 * .pi / 16
                let second = Float(segment + 1) * 2 * .pi / 16
                addLine(
                    from: eye + SIMD3<Float>(cos(first), sin(first), 0) * 0.12,
                    to: eye + SIMD3<Float>(cos(second), sin(second), 0) * 0.12,
                    color: .magenta, thickness: 0.014
                )
            }
        }
        let nose = ModelEntity(mesh: .generateSphere(radius: 0.06), materials: [UnlitMaterial(color: .yellow)])
        nose.position = HeadPoseGeometry.nose
        proxy.addChild(nose)
        addLine(from: .zero, to: [0.65, 0, 0], color: .red, thickness: 0.02)
        addLine(from: .zero, to: [0, 0.65, 0], color: .green, thickness: 0.02)
        addLine(from: .zero, to: [0, 0, 0.65], color: .blue, thickness: 0.02)
    }

    private func ringPoint(angle: Float, plane: Int) -> SIMD3<Float> {
        switch plane {
        case 0: return [1.15 * cos(angle), 1.6 * sin(angle), 0]
        case 1: return [1.15 * cos(angle), 0, sin(angle)]
        default: return [0, 1.6 * cos(angle), sin(angle)]
        }
    }

    private func addLine(from start: SIMD3<Float>, to end: SIMD3<Float>, color: NSColor, thickness: Float) {
        let direction = end - start
        let line = ModelEntity(
            mesh: .generateBox(size: [thickness, thickness, simd_length(direction)]),
            materials: [UnlitMaterial(color: color)]
        )
        line.position = (start + end) / 2
        line.orientation = simd_quatf(from: [0, 0, 1], to: simd_normalize(direction))
        proxy.addChild(line)
    }
}
