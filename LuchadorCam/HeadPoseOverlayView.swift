import AppKit
import RealityKit

@MainActor
final class HeadPoseOverlayView: ARView {
    private let light = DirectionalLight()
    private let pose = Entity()
    private(set) var mask: Entity?
    private var mirrored: Bool?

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
        light.light.intensity = 1600
        anchor.addChild(light)
        anchor.addChild(pose)
        scene.addAnchor(anchor)
        pose.isEnabled = false
    }

    required init?(coder decoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func install(_ model: Entity) {
        mask?.removeFromParent()
        mask = model
        mirrored = nil
        pose.isEnabled = false
        pose.addChild(model)
        model.scale = SIMD3(repeating: 1 / HeadPoseGeometry.maskEyeSpacingMeters)
        if HeadPoseGeometry.isFitting {
            model.components.set(OpacityComponent(opacity: 0.55))
        }
    }

    func updateTransform(_ matrix: simd_float4x4?) {
        guard let mask, let matrix, let reflected = HeadPoseGeometry.isReflected(matrix) else {
            pose.isEnabled = false
            return
        }
        if mirrored != reflected {
            var material = SimpleMaterial(color: .lightGray, roughness: 1, isMetallic: false)
            // Reflection reverses winding. Showing both sides would fill the holes with the back of the head.
            material.faceCulling = reflected ? .front : .back
            // With front faces culled, RealityKit lights the reverse side of the surface.
            light.look(at: .zero, from: reflected ? [-1, -2, -4] : [-1, 2, 4], relativeTo: nil)
            apply(material, to: mask)
            mirrored = reflected
        }
        pose.transform = Transform(matrix: matrix)
        pose.isEnabled = true
    }

    private func apply(_ material: SimpleMaterial, to entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = [material]
            entity.components.set(model)
        }
        for child in entity.children {
            apply(material, to: child)
        }
    }
}
