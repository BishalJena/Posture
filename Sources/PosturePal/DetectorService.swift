import Foundation

enum DetectorServiceError: LocalizedError {
    case helperNotFound(String)
    case helperError(String)
    case invalidOutput
    case missingBaseline

    var errorDescription: String? {
        switch self {
        case .helperNotFound(let path):
            "Posture detector helper was not found at \(path)."
        case .helperError(let message):
            message
        case .invalidOutput:
            "Posture detector returned invalid output."
        case .missingBaseline:
            "MediaPipe detector needs a fresh calibration."
        }
    }
}

struct DetectorCalibration: Decodable, Sendable {
    var type: String
    var metrics: [String: Double]
    var score: Int
}

struct DetectorReading: Decodable, Sendable {
    var type: String
    var status: String?
    var score: Int?
    var primaryIssue: String?
    var confidence: Double?
    var personVisible: Bool?
    var metrics: [String: Double]?
    var code: String?
    var message: String?

    func postureReading() throws -> PostureReading {
        if type == "error" {
            throw DetectorServiceError.helperError(message ?? code ?? "Detector failed.")
        }

        let issue = PostureIssue(rawValue: primaryIssue ?? "unknown") ?? .unknown
        let visible = personVisible ?? false
        let mappedStatus: PostureStatus
        if !visible {
            mappedStatus = .good
        } else if status == "drifting" {
            mappedStatus = .drifting
        } else {
            mappedStatus = .good
        }

        return PostureReading(
            status: mappedStatus,
            score: score ?? 100,
            primaryIssue: issue,
            confidence: confidence ?? 0,
            features: .zero,
            sampledAt: Date()
        )
    }
}

final class DetectorService: @unchecked Sendable {
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    func calibrate(duration: TimeInterval) async throws -> DetectorCalibration {
        let lines = try await runHelper(arguments: ["calibrate", "--duration", String(duration)])
        guard let data = lines.last?.data(using: .utf8) else {
            throw DetectorServiceError.invalidOutput
        }
        let decoded = try decoder.decode(DetectorCalibration.self, from: data)
        guard decoded.type == "calibration" else {
            if let error = try? decoder.decode(DetectorReading.self, from: data), error.type == "error" {
                throw DetectorServiceError.helperError(error.message ?? error.code ?? "Calibration failed.")
            }
            throw DetectorServiceError.invalidOutput
        }
        return decoded
    }

    func sample(duration: TimeInterval, profile: CalibrationProfile) async throws -> PostureReading {
        let baseline = try baselinePayload(from: profile)
        let lines = try await runHelper(arguments: ["sample", "--duration", String(duration), "--baseline", baseline])
        guard let data = lines.last?.data(using: .utf8) else {
            throw DetectorServiceError.invalidOutput
        }
        return try decoder.decode(DetectorReading.self, from: data).postureReading()
    }

    func stream(profile: CalibrationProfile) throws -> AsyncThrowingStream<PostureReading, Error> {
        let baseline = try baselinePayload(from: profile)
        let process = try makeProcess(arguments: ["stream", "--baseline", baseline, "--fps", "5", "--window", "10"])
        let output = Pipe()
        let errorOutput = Pipe()
        process.standardOutput = output
        process.standardError = errorOutput

        return AsyncThrowingStream { continuation in
            output.fileHandleForReading.readabilityHandler = { [decoder] handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                let text = String(decoding: data, as: UTF8.self)
                for line in text.split(separator: "\n") {
                    guard let lineData = String(line).data(using: .utf8) else { continue }
                    do {
                        let reading = try decoder.decode(DetectorReading.self, from: lineData).postureReading()
                        continuation.yield(reading)
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }

            do {
                try process.run()
            } catch {
                continuation.finish(throwing: error)
            }

            continuation.onTermination = { _ in
                output.fileHandleForReading.readabilityHandler = nil
                errorOutput.fileHandleForReading.readabilityHandler = nil
                if process.isRunning {
                    process.terminate()
                }
            }
        }
    }

    private func baselinePayload(from profile: CalibrationProfile) throws -> String {
        guard let metrics = profile.detectorMetrics else {
            throw DetectorServiceError.missingBaseline
        }
        let data = try encoder.encode(metrics)
        return String(decoding: data, as: UTF8.self)
    }

    private func runHelper(arguments: [String]) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = try self.makeProcess(arguments: arguments)
                    let output = Pipe()
                    let errorOutput = Pipe()
                    process.standardOutput = output
                    process.standardError = errorOutput
                    try process.run()
                    process.waitUntilExit()

                    let outputText = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    let errorText = String(decoding: errorOutput.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    let lines = outputText.split(separator: "\n").map(String.init)

                    if process.terminationStatus != 0, lines.isEmpty {
                        throw DetectorServiceError.helperError(errorText.isEmpty ? "Detector helper failed." : errorText)
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func makeProcess(arguments: [String]) throws -> Process {
        let helperPath = try helperURL().path
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath())
        process.arguments = [helperPath, "--camera", "0"] + arguments
        process.currentDirectoryURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return process
    }

    private func helperURL() throws -> URL {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("posture_detector.py"),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }

        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("tools/posture_detector/posture_detector.py")
        if FileManager.default.fileExists(atPath: devURL.path) {
            return devURL
        }

        throw DetectorServiceError.helperNotFound(devURL.path)
    }

    private func pythonPath() -> String {
        if let override = ProcessInfo.processInfo.environment["POSTUREPAL_PYTHON"], !override.isEmpty {
            return override
        }
        return "/usr/bin/python3"
    }
}
