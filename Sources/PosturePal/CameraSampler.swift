@preconcurrency import AVFoundation
import Foundation

enum CameraSamplerError: Error {
    case denied
    case unavailable
    case alreadyRunning
}

final class CameraSampler: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let estimator = VisionPoseEstimator()
    private let queue = DispatchQueue(label: "app.posturepal.camera")
    private var completion: ((Result<[PoseObservation], CameraSamplerError>) -> Void)?
    private var streamHandler: ((PoseObservation) -> Void)?
    private var observations: [PoseObservation] = []
    private var isRunningSample = false
    private var isStreaming = false

    var cameraName: String {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)?.localizedName ?? "Unknown Camera"
    }

    func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default:
            return false
        }
    }

    func sampleObservations(duration: TimeInterval) async throws -> [PoseObservation] {
        guard await requestPermission() else {
            throw CameraSamplerError.denied
        }

        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.startSample(duration: duration) { result in
                    switch result {
                    case .success(let observations):
                        continuation.resume(returning: observations)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }

    func startContinuousObservations(_ handler: @escaping @Sendable (PoseObservation) -> Void) async throws {
        guard await requestPermission() else {
            throw CameraSamplerError.denied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard !self.isRunningSample, !self.isStreaming else {
                    continuation.resume(throwing: CameraSamplerError.alreadyRunning)
                    return
                }
                guard self.configureSession() else {
                    continuation.resume(throwing: CameraSamplerError.unavailable)
                    return
                }

                self.streamHandler = handler
                self.isStreaming = true
                self.session.startRunning()
                continuation.resume()
            }
        }
    }

    func stopContinuousObservations() {
        queue.async {
            guard self.isStreaming else { return }
            self.isStreaming = false
            self.streamHandler = nil
            self.session.stopRunning()
        }
    }

    private func startSample(
        duration: TimeInterval,
        completion: @escaping (Result<[PoseObservation], CameraSamplerError>) -> Void
    ) {
        guard !isRunningSample, !isStreaming else {
            completion(.failure(.alreadyRunning))
            return
        }

        guard configureSession() else {
            completion(.failure(.unavailable))
            return
        }

        observations = []
        self.completion = completion
        isRunningSample = true

        session.startRunning()
        queue.asyncAfter(deadline: .now() + duration) {
            self.finish()
        }
    }

    private func finish() {
        guard isRunningSample else { return }
        session.stopRunning()
        isRunningSample = false
        let result = observations
        observations = []
        completion?(.success(result))
        completion = nil
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let observation = estimator.estimate(from: sampleBuffer)

        if isStreaming {
            streamHandler?(observation)
            return
        }

        // Keep a rolling sample across the whole capture window instead of
        // only the first frames, which makes calibration/confidence brittle.
        observations.append(observation)
        if observations.count > 120 {
            observations.removeFirst(observations.count - 120)
        }
    }

    private func configureSession() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return false
        }

        session.beginConfiguration()
        session.sessionPreset = .medium
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            return false
        }
        session.addOutput(output)
        session.commitConfiguration()
        return true
    }
}
