import SwiftUI

struct ContentView: View {
    @StateObject private var cameraController = CameraController()

    var body: some View {
        ZStack {
            CameraPreview(controller: cameraController, detection: cameraController.detection)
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
                        get: { cameraController.selectedCameraID },
                        set: { cameraController.selectCamera($0) }
                    )) {
                        if cameraController.cameras.isEmpty {
                            Text("カメラなし").tag("")
                        }
                        ForEach(cameraController.cameras) { camera in
                            Text(camera.name).tag(camera.id)
                        }
                    }
                    .frame(maxWidth: 360)
                    Button("一覧を更新") { cameraController.refreshCameras() }
                }
                .padding(6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                Text("顔: 緑枠 / Vision leftEye: 水色 / rightEye: オレンジ")
                    .font(.caption)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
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
}
