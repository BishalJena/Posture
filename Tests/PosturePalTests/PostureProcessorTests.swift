import Testing
import Foundation
@testable import PosturePal

struct PostureProcessorTests {
    private let processor = PostureProcessor()

    @Test
    func scoreDropsForForwardHeadDrift() throws {
        let baselineObs = Array(repeating: makeObservation(), count: 8)
        let metadata = CalibrationProfile.DeviceMetadata(deviceModel: "TestMac", cameraName: "TestCam")
        let profile = try #require(
            processor.baseline(from: baselineObs, sensitivity: .balanced, metadata: metadata)
        )

        let drifted = Array(repeating: makeObservation(headX: 0.62), count: 10)
        let reading = processor.evaluate(observations: drifted, profile: profile)

        #expect(reading.status == .drifting)
        #expect(reading.primaryIssue == .headForward)
        #expect(reading.score < 90)
    }

    @Test
    func lowConfidenceReturnsUnknown() throws {
        let metadata = CalibrationProfile.DeviceMetadata(deviceModel: "TestMac", cameraName: "TestCam")
        let profile = try #require(
            processor.baseline(from: Array(repeating: makeObservation(), count: 8), sensitivity: .gentle, metadata: metadata)
        )

        let lowConfidence = Array(repeating: makeObservation(confidence: 0.1), count: 8)
        let reading = processor.evaluate(observations: lowConfidence, profile: profile)

        #expect(reading.status == .good)
        #expect(reading.primaryIssue == .unknown)
        #expect(reading.score == 100)
    }

    @Test
    func noPersonDoesNotPenalizeUser() throws {
        let metadata = CalibrationProfile.DeviceMetadata(deviceModel: "TestMac", cameraName: "TestCam")
        let profile = try #require(
            processor.baseline(from: Array(repeating: makeObservation(), count: 8), sensitivity: .balanced, metadata: metadata)
        )

        let noPerson = Array(repeating: PoseObservation(confidence: 0), count: 10)
        let reading = processor.evaluate(observations: noPerson, profile: profile)

        #expect(reading.status == .good)
        #expect(reading.score == 100)
    }

    @Test
    func faceOnlyCloseToCameraTriggersTooClose() throws {
        let metadata = CalibrationProfile.DeviceMetadata(deviceModel: "TestMac", cameraName: "TestCam")
        let profile = try #require(
            processor.baseline(from: Array(repeating: makeObservation(), count: 8), sensitivity: .balanced, metadata: metadata)
        )

        let closeFaceOnly = Array(repeating: PoseObservation(faceWidth: 0.38, confidence: 0.5), count: 8)
        let reading = processor.evaluate(observations: closeFaceOnly, profile: profile)

        #expect(reading.status == .drifting)
        #expect(reading.primaryIssue == .tooClose)
    }

    @Test
    func increasedUpperBodyScaleTriggersTooClose() throws {
        let metadata = CalibrationProfile.DeviceMetadata(deviceModel: "TestMac", cameraName: "TestCam")
        let profile = try #require(
            processor.baseline(from: Array(repeating: makeObservation(), count: 8), sensitivity: .balanced, metadata: metadata)
        )

        let closeBody = Array(repeating: makeObservation(leftShoulderX: 0.32, rightShoulderX: 0.68, faceWidth: 0.18), count: 8)
        let reading = processor.evaluate(observations: closeBody, profile: profile)

        #expect(reading.status == .drifting)
        #expect(reading.primaryIssue == .tooClose)
    }

    private func makeObservation(headX: CGFloat = 0.5, confidence: Double = 0.95) -> PoseObservation {
        PoseObservation(
            headCenter: CGPoint(x: headX, y: 0.8),
            leftShoulder: CGPoint(x: 0.4, y: 0.6),
            rightShoulder: CGPoint(x: 0.6, y: 0.6),
            leftHip: CGPoint(x: 0.43, y: 0.35),
            rightHip: CGPoint(x: 0.57, y: 0.35),
            faceWidth: 0.18,
            confidence: confidence
        )
    }

    private func makeObservation(
        leftShoulderX: CGFloat,
        rightShoulderX: CGFloat,
        faceWidth: Double,
        confidence: Double = 0.95
    ) -> PoseObservation {
        PoseObservation(
            headCenter: CGPoint(x: 0.5, y: 0.8),
            leftShoulder: CGPoint(x: leftShoulderX, y: 0.6),
            rightShoulder: CGPoint(x: rightShoulderX, y: 0.6),
            leftHip: CGPoint(x: leftShoulderX + 0.03, y: 0.35),
            rightHip: CGPoint(x: rightShoulderX - 0.03, y: 0.35),
            faceWidth: faceWidth,
            confidence: confidence
        )
    }
}
