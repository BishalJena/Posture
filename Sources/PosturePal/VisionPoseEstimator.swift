@preconcurrency import AVFoundation
import Foundation
import Vision

final class VisionPoseEstimator: @unchecked Sendable {
    func estimate(from sampleBuffer: CMSampleBuffer) -> PoseObservation {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return PoseObservation(confidence: 0)
        }

        let bodyRequest = VNDetectHumanBodyPoseRequest()
        let faceRequest = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up,
            options: [:]
        )

        do {
            try handler.perform([bodyRequest, faceRequest])
        } catch {
            return PoseObservation(confidence: 0)
        }

        let body = bodyRequest.results?.max(by: { lhs, rhs in
            confidenceSum(lhs) < confidenceSum(rhs)
        })
        let face = faceRequest.results?.first

        var observation = PoseObservation(
            headCenter: nil,
            leftShoulder: nil,
            rightShoulder: nil,
            leftHip: nil,
            rightHip: nil,
            faceWidth: face.map { Double($0.boundingBox.width) },
            confidence: 0
        )

        guard let body else {
            observation.confidence = face == nil ? 0 : 0.5
            return observation
        }

        let leftShoulder = recognizedPoint(.leftShoulder, in: body)
        let rightShoulder = recognizedPoint(.rightShoulder, in: body)
        let leftHip = recognizedPoint(.leftHip, in: body)
        let rightHip = recognizedPoint(.rightHip, in: body)
        let nose = recognizedPoint(.nose, in: body)
        let neck = recognizedPoint(.neck, in: body)

        observation.leftShoulder = leftShoulder?.location
        observation.rightShoulder = rightShoulder?.location
        observation.leftHip = leftHip?.location
        observation.rightHip = rightHip?.location
        observation.headCenter = nose?.location ?? neck?.location ?? faceCenter(face)

        let keypoints = [leftShoulder, rightShoulder, leftHip, rightHip, nose, neck]
        let visibleCount = keypoints.compactMap { $0 }.count
        var confidence = Double(visibleCount) / Double(keypoints.count)
        if face != nil {
            confidence = max(confidence, 0.5)
        }
        observation.confidence = confidence
        return observation
    }
}

private func recognizedPoint(
    _ name: VNHumanBodyPoseObservation.JointName,
    in observation: VNHumanBodyPoseObservation
) -> VNRecognizedPoint? {
    guard let point = try? observation.recognizedPoint(name), point.confidence >= 0.15 else {
        return nil
    }
    return point
}

private func confidenceSum(_ observation: VNHumanBodyPoseObservation) -> Float {
    let names: [VNHumanBodyPoseObservation.JointName] = [
        .nose,
        .neck,
        .leftShoulder,
        .rightShoulder,
        .leftHip,
        .rightHip
    ]
    return names.compactMap { try? observation.recognizedPoint($0).confidence }.reduce(0, +)
}

private func faceCenter(_ face: VNFaceObservation?) -> CGPoint? {
    guard let box = face?.boundingBox else { return nil }
    return CGPoint(x: box.midX, y: box.midY)
}
