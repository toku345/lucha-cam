import AVFoundation
import Synchronization
import XCTest

final class CameraSessionStateTests: XCTestCase {
    func testQueuedErrorFromPreviousInputCannotAffectRunningCamera() {
        let session = AVCaptureSession()
        let state = CameraSessionState()
        let received = Mutex<[UUID]>([])
        let first = UUID()
        let second = UUID()
        let receive: @Sendable (UUID, String) -> Void = { generation, _ in
            received.withLock { $0.append(generation) }
        }

        state.observeErrors(on: session, generation: first, receive: receive)
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
        state.invalidate()
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
        state.observeErrors(on: session, generation: second, receive: receive)
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)

        // Drain the queued notifications only after the second camera starts.
        let pending = received.withLock { $0 }
        XCTAssertEqual(pending, [first, second])
        for generation in pending {
            let current = generation == second
            XCTAssertEqual(state.recordRuntimeError(for: generation), current)
            XCTAssertEqual(state.needsRebuild(isRunning: true), current)
        }
    }

    func testRefreshOnlyRebuildsUnconfiguredStoppedOrFailedSession() {
        let session = AVCaptureSession()
        let state = CameraSessionState()
        let generation = UUID()
        XCTAssertTrue(state.needsRebuild(isRunning: true))
        state.observeErrors(on: session, generation: generation) { _, _ in }
        XCTAssertFalse(state.needsRebuild(isRunning: true))
        XCTAssertTrue(state.needsRebuild(isRunning: false))
        XCTAssertTrue(state.recordRuntimeError(for: generation))
        XCTAssertTrue(state.needsRebuild(isRunning: true))
        state.invalidate()
        XCTAssertFalse(state.recordRuntimeError(for: generation))
        state.observeErrors(on: session, generation: UUID()) { _, _ in }
        XCTAssertFalse(state.needsRebuild(isRunning: true))
    }

    private final class PresetSession: CameraPresetSession {
        var sessionPreset: AVCaptureSession.Preset = .high
        var supportsHigh = true
        var inputSupports720p = false

        func canSetSessionPreset(_ preset: AVCaptureSession.Preset) -> Bool {
            preset == .high ? supportsHigh : preset == .hd1280x720 && inputSupports720p
        }
    }

    func testSwitchFrom720pToUnsupportedCamera() {
        let session = PresetSession()
        XCTAssertTrue(session.configureCameraInput {
            session.inputSupports720p = true
            return true
        })
        XCTAssertEqual(session.sessionPreset, .hd1280x720)
        XCTAssertTrue(session.configureCameraInput {
            XCTAssertEqual(session.sessionPreset, .high)
            session.inputSupports720p = false
            return true
        })
        XCTAssertEqual(session.sessionPreset, .high)
    }

    func testPresetAndInputFailuresStopConfiguration() {
        let session = PresetSession()
        session.sessionPreset = .hd1280x720
        session.supportsHigh = false
        XCTAssertFalse(session.configureCameraInput {
            XCTFail("Unsupported preset must not be used to add an input")
            return true
        })
        session.supportsHigh = true
        session.inputSupports720p = true
        XCTAssertFalse(session.configureCameraInput { false })
        XCTAssertEqual(session.sessionPreset, .high)
    }
}
