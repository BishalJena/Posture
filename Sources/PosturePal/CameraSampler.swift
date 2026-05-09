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
    private var observations: [PoseObservation] = []
    private var isRunningSample = false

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

    private func startSample(
        duration: TimeInterval,
        completion: @escaping (Result<[PoseObservation], CameraSamplerError>) -> Void
    ) {
        guard !isRunningSample else {
            completion(.failure(.alreadyRunning))
            return
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
              let input = try? AVCaptureDeviceInput(device: device) else {
            completion(.failure(.unavailable))
            return
        }

        observations = []
        self.completion = completion
        isRunningSample = true

        session.beginConfiguration()
        session.sessionPreset = .medium
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }

        if session.canAddInput(input) {
            session.addInput(input)
        }

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        session.commitConfiguration()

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
        if observations.count < 18 {
            observations.append(estimator.estimate(from: sampleBuffer))
        }
    }
}
