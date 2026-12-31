import AVFoundation
import Combine
import Dispatch

// Session configuration and lifecycle state are confined to sessionQueue. Published UI
// state is MainActor-isolated; frames are handled by the serial detectionQueue.
final class CameraController: NSObject, ObservableObject, @unchecked Sendable {
    @MainActor @Published private(set) var message: String? = "カメラを準備しています…"
    @MainActor @Published private(set) var detection: FaceDetection?
    @MainActor @Published private(set) var detectionError: String?

    @MainActor @Published private(set) var cameraSelection = CameraSelection()
    @MainActor private var detectionGeneration = UUID()

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "local.LuchadorCam.capture")
    private let detectionQueue = DispatchQueue(label: "local.LuchadorCam.face-detection")
    private var faceDetector: FaceDetector?
    private var wantsToRun = false
    private let sessionState = CameraSessionState()
    private var selection = CameraSelection()

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(sessionStopped),
            name: AVCaptureSession.didStopRunningNotification, object: session
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func start() {
        sessionQueue.async {
            guard !self.wantsToRun else { return }
            self.wantsToRun = true

            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                self.updateCamera()
            case .notDetermined:
                self.show("カメラの使用を許可してください。")
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.sessionQueue.async {
                        guard self.wantsToRun else { return }
                        if granted {
                            self.updateCamera()
                        } else {
                            self.showPermissionDenied()
                        }
                    }
                }
            case .denied:
                self.showPermissionDenied()
            case .restricted:
                self.show("このMacではカメラの使用が制限されています。")
            @unknown default:
                self.show("カメラの権限状態を確認できませんでした。")
            }
        }
    }

    func selectCamera(_ id: String) {
        guard !id.isEmpty else { return }
        sessionQueue.async { self.updateCamera(manualID: id) }
    }

    func refreshCameras() {
        sessionQueue.async { self.updateCamera() }
    }

    private func updateCamera(manualID: String? = nil) {
        guard wantsToRun else { return }
        var devices: [AVCaptureDevice] = []
        let authorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        guard selection.updateIfAuthorized(authorized, manualID: manualID, inventory: {
            devices = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInWideAngleCamera, .external, .deskViewCamera],
                mediaType: .video, position: .unspecified
            ).devices.filter { $0.isConnected }
            let options = devices.map {
                CameraOption(id: $0.uniqueID, name: $0.localizedName, isDeskView: $0.deviceType == .deskViewCamera)
            }
            return (options, AVCaptureDevice.default(for: .video)?.uniqueID)
        }) else { return }
        DispatchQueue.main.async { [selection] in self.cameraSelection = selection }

        guard let id = selection.selectedID else {
            show(devices.isEmpty ? "カメラを接続して「一覧を更新」を押してください。" : "カメラを選んでください。")
            return
        }
        guard let camera = devices.first(where: { $0.uniqueID == id }) else {
            if sessionState.isConfigured { resetSession() }
            show("選択したカメラが見つかりません。別のカメラを選ぶか、接続後に一覧を更新してください。")
            return
        }

        let input = (session.inputs.first as? AVCaptureDeviceInput)?.device
        if selection.matchesInput(id: input?.uniqueID, isConnected: input?.isConnected == true),
            !sessionState.needsRebuild(isRunning: session.isRunning) {
            return
        }
        if sessionState.isConfigured { resetSession() }
        guard configureSession(camera: camera) else { return }
        startConfiguredSession()
    }

    private func resetSession() {
        show("カメラを切り替えています…")
        sessionState.invalidate()
        // Invalidate queued results before accepting frames from the next input.
        DispatchQueue.main.async { self.detectionGeneration = UUID() }
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        for output in session.outputs {
            (output as? AVCaptureVideoDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
            session.removeOutput(output)
        }
        for input in session.inputs { session.removeInput(input) }
        session.commitConfiguration()
        faceDetector = nil
    }

    func stop() {
        sessionQueue.async {
            self.wantsToRun = false
            if self.session.isRunning {
                self.session.stopRunning()
            }
            NSLog("Capture session stopped (isRunning=%@)", self.session.isRunning ? "true" : "false")
            self.show("カメラを停止しました。")
        }
    }

    private func startConfiguredSession() {
        show("カメラを開始しています…")
        session.startRunning()
        NSLog("Capture session start completed (isRunning=%@)", session.isRunning ? "true" : "false")
        show(session.isRunning ? nil : "カメラを開始できませんでした。接続や他のアプリでの使用状況を確認してください。")
    }

    private func configureSession(camera: AVCaptureDevice) -> Bool {
        do {
            let input = try AVCaptureDeviceInput(device: camera)
            session.beginConfiguration()
            defer { session.commitConfiguration() }

            guard session.configureCameraInput(addInput: {
                guard session.canAddInput(input) else { return false }
                session.addInput(input)
                return true
            }) else {
                show("カメラ入力を追加できませんでした。")
                return false
            }
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            guard session.canAddOutput(output) else {
                session.removeInput(input)
                show("顔検出用のカメラ出力を追加できませんでした。")
                return false
            }
            session.addOutput(output)
            guard let connection = output.connection(with: .video) else {
                session.removeOutput(output)
                session.removeInput(input)
                show("顔検出用の接続を取得できませんでした。")
                return false
            }
            connection.automaticallyAdjustsVideoMirroring = false
            if connection.isVideoMirroringSupported {
                connection.isVideoMirrored = false
            }
            if connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0
            }
            guard connection.videoRotationAngle == 0, !connection.isVideoMirrored else {
                session.removeOutput(output)
                session.removeInput(input)
                show("このカメラでは回転0°・非反転の検出入力を設定できませんでした。")
                return false
            }
            let generation = UUID()
            DispatchQueue.main.async { self.detectionGeneration = generation }
            let detector = FaceDetector { [weak self] detection, error in
                DispatchQueue.main.async {
                    guard let self, self.message == nil, self.detectionGeneration == generation else { return }
                    self.detection = detection
                    self.detectionError = error
                }
            }
            faceDetector = detector
            output.setSampleBufferDelegate(detector, queue: detectionQueue)
            NSLog(
                "VideoDataOutput configured: rotation=%.0f, mirrored=%@, discardsLate=%@",
                connection.videoRotationAngle, connection.isVideoMirrored ? "true" : "false",
                output.alwaysDiscardsLateVideoFrames ? "true" : "false"
            )
            NSLog("Selected camera: %@", camera.localizedName)
            sessionState.observeErrors(on: session, generation: generation) { [weak self] generation, detail in
                self?.sessionFailed(generation: generation, detail: detail)
            }
            return true
        } catch {
            show("カメラを使用できません: \(error.localizedDescription)")
            return false
        }
    }

    private func showPermissionDenied() {
        show("カメラへのアクセスが拒否されています。システム設定 → プライバシーとセキュリティ → カメラでLuchadorCamを許可し、アプリを起動し直してください。")
    }

    private func show(_ text: String?) {
        DispatchQueue.main.async {
            self.message = text
            if text != nil {
                self.detection = nil
                self.detectionError = nil
            }
        }
    }

    private func sessionFailed(generation: UUID, detail: String) {
        sessionQueue.async {
            guard self.wantsToRun, self.sessionState.recordRuntimeError(for: generation) else { return }
            self.show("カメラでエラーが発生しました: \(detail)\n「一覧を更新」を押して再試行してください。")
        }
    }

    @objc private func sessionStopped() {
        sessionQueue.async {
            guard self.wantsToRun, self.sessionState.isConfigured, !self.session.isRunning else { return }
            self.show("カメラの映像が停止しました。接続を確認し、「一覧を更新」を押してください。")
        }
    }
}
