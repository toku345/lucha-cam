import simd
import SwiftUI

struct ContentView: View {
    @StateObject private var cameraController = CameraController()
    @StateObject private var mask = MaskModel()
    @State private var showsHeadPose = false

    var body: some View {
        ZStack {
            CameraPreview(
                controller: cameraController, detection: cameraController.detection, mask: mask.entity
            )
            if let message = cameraController.message {
                Text(message)
                    .multilineTextAlignment(.center)
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()
            }
            VStack {
                HStack {
                    Picker("カメラ", selection: Binding(
                        get: { cameraController.cameraSelection.selectedID ?? "" },
                        set: { cameraController.selectCamera($0) }
                    )) {
                        if cameraController.cameraSelection.selectedID == nil {
                            Text(cameraController.cameraSelection.options.isEmpty
                                ? "カメラなし" : "カメラを選んでください").tag("")
                        }
                        ForEach(cameraController.cameraSelection.options) { camera in
                            Text(camera.name).tag(camera.id)
                        }
                    }
                    .frame(maxWidth: 360)
                    Button("一覧を更新") { cameraController.refreshCameras() }
                }
                .padding(6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                Toggle("3D無地マスク", isOn: $showsHeadPose)
                    .toggleStyle(.switch)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                Text("顔: 緑枠 / Vision leftEye: 水色 / rightEye: オレンジ")
                    .font(.caption)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                if showsHeadPose {
                    if let status = mask.message {
                        Text(status)
                            .font(.caption)
                            .padding(6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    } else if let detection = cameraController.detection {
                        Text(timingDescription(detection))
                            .font(.caption.monospacedDigit())
                            .padding(6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        if let message = detection.pose.message {
                            Text(message)
                                .padding(6)
                                .background(.regularMaterial)
                        }
                    }
                }
                if let error = cameraController.detectionError {
                    Text(error)
                        .padding(6)
                        .background(.regularMaterial)
                }
                Spacer()
                if HeadPoseGeometry.isFitting, mask.entity != nil {
                    Text(fitDescription(cameraController.detection?.fit))
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.center)
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(8)
        }
        .onChange(of: showsHeadPose, initial: true) { _, enabled in
            mask.setEnabled(enabled)
        }
        .onDisappear {
            mask.setEnabled(false)
            showsHeadPose = false
        }
        .frame(minWidth: 640, minHeight: 480)
    }

    private func fitDescription(_ fit: FitMeasurements?) -> String {
        func ratio(_ value: CGFloat?) -> String {
            value.map { String(format: "%.2f", $0) } ?? "—"
        }
        return "正面で計測（両目間隔 = 1）  黄：鼻下・口中心・顎先と輪郭\n"
            + "目→鼻下 \(ratio(fit?.eyeToNose))　鼻下→口 \(ratio(fit?.noseToMouth))　"
            + "口→顎 \(ratio(fit?.mouthToChin))　目→顎 \(ratio(fit?.eyeToChin))"
    }

    private func timingDescription(_ detection: FaceDetection) -> String {
        let interval = detection.intervalMilliseconds.map { String(format: "%.0f ms", $0) } ?? "—"
        var fit = ""
        if HeadPoseGeometry.isFitting, let angles = detection.angles,
            let first = detection.leftEye, let second = detection.rightEye,
            let matrix = HeadPoseGeometry.imageTransform(
                angles: angles, firstEye: first, secondEye: second, imageSize: detection.imageSize
            ) {
            fit = String(
                format: " / yaw %.0f° pitch %.0f° 基準幅 %.1f%%",
                angles.yaw * 180 / .pi, angles.pitch * 180 / .pi,
                100 * simd_length(matrix.columns.0) / Float(detection.imageSize.width)
            )
        }
        return String(
            format: "検出処理 %.1f ms / 開始間隔 %@（映像全体の遅延ではありません）",
            detection.processingMilliseconds, interval
        ) + fit
    }
}
