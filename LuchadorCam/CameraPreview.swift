import AppKit
import AVFoundation
import RealityKit
import SwiftUI

struct CameraPreview: NSViewRepresentable {
    let controller: CameraController
    let detection: FaceDetection?
    let mask: Entity?

    func makeNSView(context: Context) -> CameraPreviewView {
        CameraPreviewView(controller: controller)
    }

    func updateNSView(_ nsView: CameraPreviewView, context: Context) {
        nsView.updateDetection(detection, mask: mask)
    }

    static func dismantleNSView(_ nsView: CameraPreviewView, coordinator: ()) {
        nsView.controller.stop()
    }
}

@MainActor
final class CameraPreviewView: NSView {
    // Preview conversion APIs return top-left-origin display coordinates.
    // Let AppKit flip the backing-layer geometry to match, including shape paths.
    override var isFlipped: Bool { true }

    let controller: CameraController
    private let previewLayer: AVCaptureVideoPreviewLayer
    private let maskLayer = CALayer()
    private let maskImage = MaskImage.image
    private let faceLayer = CAShapeLayer()
    private let leftEyeLayer = CAShapeLayer()
    private let rightEyeLayer = CAShapeLayer()
    private var detection: FaceDetection?
    private var loggedPreview = false
    private var headPoseView: HeadPoseOverlayView?
    private let markers = MarkerView()
    private let contourLayer = CAShapeLayer()
    private let fitPoints = CAShapeLayer()
    private var debugLayers: [CAShapeLayer] {
        [faceLayer, contourLayer, fitPoints, leftEyeLayer, rightEyeLayer]
    }

    init(controller: CameraController) {
        self.controller = controller
        previewLayer = AVCaptureVideoPreviewLayer(session: controller.session)
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
        maskLayer.isHidden = true
        maskLayer.anchorPoint = .zero
        maskLayer.position = .zero
        if let maskImage {
            maskLayer.contents = maskImage
            maskLayer.bounds = CGRect(x: 0, y: 0, width: maskImage.width, height: maskImage.height)
        }
        previewLayer.addSublayer(maskLayer)
        faceLayer.strokeColor = NSColor.systemGreen.cgColor
        faceLayer.fillColor = nil
        faceLayer.lineWidth = 2
        leftEyeLayer.fillColor = NSColor.systemCyan.cgColor
        rightEyeLayer.fillColor = NSColor.systemOrange.cgColor
        contourLayer.strokeColor = NSColor.systemYellow.cgColor
        contourLayer.fillColor = nil
        contourLayer.lineWidth = 2
        fitPoints.fillColor = NSColor.systemYellow.cgColor
        fitPoints.strokeColor = NSColor.black.cgColor
        markers.wantsLayer = true
        addSubview(markers)
        for debugLayer in debugLayers {
            markers.layer?.addSublayer(debugLayer)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        markers.frame = bounds
        headPoseView?.frame = bounds
        drawDetection()
        CATransaction.commit()
    }

    func updateDetection(_ detection: FaceDetection?, mask: Entity?) {
        self.detection = detection
        if let mask {
            if headPoseView?.mask !== mask {
                let overlay = headPoseView ?? HeadPoseOverlayView(frame: bounds)
                overlay.install(mask)
                if headPoseView == nil {
                    addSubview(overlay, positioned: .below, relativeTo: markers)
                    headPoseView = overlay
                }
            }
        } else {
            headPoseView?.removeFromSuperview()
            headPoseView = nil
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawDetection()
        CATransaction.commit()
    }

    private func drawDetection() {
        for debugLayer in debugLayers {
            debugLayer.frame = previewLayer.bounds
        }
        maskLayer.isHidden = true
        guard let detection, let connection = previewLayer.connection else {
            headPoseView?.updateTransform(nil)
            drawFitMarkers(nil)
            faceLayer.path = nil
            leftEyeLayer.path = nil
            rightEyeLayer.path = nil
            return
        }
        drawFitMarkers(headPoseView == nil ? nil : detection.fit)
        if !loggedPreview {
            NSLog(
                "Preview mapping: rotation=%.0f, mirrored=%@, gravity=%@",
                connection.videoRotationAngle, connection.isVideoMirrored ? "true" : "false",
                previewLayer.videoGravity.rawValue
            )
            NSLog(
                "Overlay geometry: viewFlipped=%@, rootFlipped=%@, shapeContentsFlipped=%@",
                isFlipped ? "true" : "false", layer?.isGeometryFlipped == true ? "true" : "false",
                faceLayer.contentsAreFlipped() ? "true" : "false"
            )
            loggedPreview = true
        }
        // Conversion APIs account for preview rotation, mirroring and aspect-fill.
        // Paths share previewLayer's local coordinates; no extra Y/mirror transform.
        let rect = previewLayer.layerRectConverted(
            fromMetadataOutputRect: FaceGeometry.metadataRect(fromVision: detection.boundingBox)
        )
        faceLayer.path = CGPath(rect: rect, transform: nil)
        let leftEye = previewPoint(detection.leftEye)
        let rightEye = previewPoint(detection.rightEye)
        leftEyeLayer.path = eyePath(leftEye)
        rightEyeLayer.path = eyePath(rightEye)
        if headPoseView != nil {
            drawHeadPose(detection)
        } else if let maskImage, let leftEye, let rightEye,
            let transform = MaskGeometry.transform(
                imageSize: CGSize(width: maskImage.width, height: maskImage.height),
                leftEye: leftEye, rightEye: rightEye
            ) {
            // Zero anchor/position lets the affine transform map PNG pixels directly.
            maskLayer.setAffineTransform(transform)
            maskLayer.isHidden = false
        }
    }

    private func drawFitMarkers(_ fit: FitMeasurements?) {
        guard let fit else {
            contourLayer.path = nil
            fitPoints.path = nil
            return
        }
        let outline = CGMutablePath()
        let points = fit.contour.compactMap { previewPoint($0) }
        if !points.isEmpty { outline.addLines(between: points) }
        contourLayer.path = outline
        let dots = CGMutablePath()
        for center in [fit.nose, fit.mouth, fit.chin].compactMap({ previewPoint($0) }) {
            dots.addEllipse(in: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8))
        }
        fitPoints.path = dots
    }

    private func drawHeadPose(_ detection: FaceDetection) {
        guard let angles = detection.angles, let firstEye = detection.leftEye, let secondEye = detection.rightEye,
            let imageTransform = HeadPoseGeometry.imageTransform(
                angles: angles, firstEye: firstEye, secondEye: secondEye, imageSize: detection.imageSize
            ),
            let origin = previewPoint(.zero), let unitX = previewPoint(CGPoint(x: 1, y: 0)),
            let unitY = previewPoint(CGPoint(x: 0, y: 1)),
            let viewport = HeadPoseGeometry.viewportTransform(
                imageSize: detection.imageSize, viewSize: bounds.size,
                origin: origin, unitX: unitX, unitY: unitY
            ) else {
            headPoseView?.updateTransform(nil)
            return
        }
        headPoseView?.updateTransform(viewport * imageTransform)
    }

    private func previewPoint(_ point: CGPoint?) -> CGPoint? {
        guard let point else { return nil }
        return previewLayer.layerPointConverted(
            fromCaptureDevicePoint: FaceGeometry.capturePoint(fromVision: point)
        )
    }

    private func eyePath(_ center: CGPoint?) -> CGPath? {
        guard let center else { return nil }
        return CGPath(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10), transform: nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
        guard let window else {
            controller.stop()
            return
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification, object: window
        )
        controller.start()
    }

    @objc private func windowWillClose() {
        controller.stop()
    }
}

private final class MarkerView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
