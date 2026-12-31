import AVFoundation

// Access only on sessionQueue. The notification callback forwards immutable values.
final class CameraSessionState {
    private var generation: UUID?
    private var observer: NSObjectProtocol?
    private var hasRuntimeError = false

    var isConfigured: Bool { generation != nil }

    deinit {
        invalidate()
    }

    func observeErrors(
        on session: AVCaptureSession,
        generation: UUID,
        receive: @escaping @Sendable (UUID, String) -> Void
    ) {
        invalidate()
        self.generation = generation
        observer = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { notification in
            let detail = (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription
                ?? "接続や他のアプリでの使用状況を確認してください。"
            receive(generation, detail)
        }
    }

    func invalidate() {
        generation = nil
        hasRuntimeError = false
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }

    func recordRuntimeError(for generation: UUID) -> Bool {
        guard self.generation == generation else { return false }
        hasRuntimeError = true
        return true
    }

    func needsRebuild(isRunning: Bool) -> Bool {
        !isConfigured || !isRunning || hasRuntimeError
    }
}

protocol CameraPresetSession: AnyObject {
    var sessionPreset: AVCaptureSession.Preset { get set }
    func canSetSessionPreset(_ preset: AVCaptureSession.Preset) -> Bool
}

extension AVCaptureSession: CameraPresetSession {}

extension CameraPresetSession {
    func configureCameraInput(addInput: () -> Bool) -> Bool {
        // A previous camera's 720p preset can prevent adding the next input.
        if sessionPreset != .high {
            guard canSetSessionPreset(.high) else { return false }
            sessionPreset = .high
        }
        guard addInput() else { return false }
        if canSetSessionPreset(.hd1280x720) {
            sessionPreset = .hd1280x720
        }
        return true
    }
}
