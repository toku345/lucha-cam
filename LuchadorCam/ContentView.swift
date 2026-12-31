import SwiftUI

struct ContentView: View {
    @StateObject private var cameraController = CameraController()
    @State private var showsHeadPose = false

    var body: some View {
        ZStack {
            CameraPreview(
                controller: cameraController, detection: cameraController.detection, showsHeadPose: showsHeadPose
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
                Toggle("3D追従の実験表示", isOn: $showsHeadPose)
                    .toggleStyle(.switch)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                Text("顔: 緑枠 / Vision leftEye: 水色 / rightEye: オレンジ")
                    .font(.caption)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                if showsHeadPose {
                    Text("3Dの目: 紫 / 鼻: 黄 / 軸: X赤・Y緑・Z青（近似・未調整）")
                        .font(.caption)
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    if let detection = cameraController.detection {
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
            }
            .padding(8)
        }
        .frame(minWidth: 640, minHeight: 480)
    }

    private func timingDescription(_ detection: FaceDetection) -> String {
        let interval = detection.intervalMilliseconds.map { String(format: "%.0f ms", $0) } ?? "—"
        return String(
            format: "検出処理 %.1f ms / 開始間隔 %@（映像全体の遅延ではありません）",
            detection.processingMilliseconds, interval
        )
    }
}
