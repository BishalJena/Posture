import Foundation

final class PostureProcessor {
    func features(from observation: PoseObservation) -> PostureFeatures? {
        guard observation.hasUsableUpperBody,
              let head = observation.headCenter,
              let leftShoulder = observation.leftShoulder,
              let rightShoulder = observation.rightShoulder else {
            return nil
        }

        let shoulderMid = CGPoint(
            x: (leftShoulder.x + rightShoulder.x) / 2,
            y: (leftShoulder.y + rightShoulder.y) / 2
        )
        let shoulderWidth = max(leftShoulder.distance(to: rightShoulder), 0.001)
        let shoulderSlope = abs(Double(rightShoulder.y - leftShoulder.y)) / shoulderWidth

        var torsoLean = 0.0
        if let leftHip = observation.leftHip, let rightHip = observation.rightHip {
            let hipMid = CGPoint(x: (leftHip.x + rightHip.x) / 2, y: (leftHip.y + rightHip.y) / 2)
            torsoLean = abs(Double(shoulderMid.x - hipMid.x)) / shoulderWidth
        }

        return PostureFeatures(
            headOffsetX: Double(head.x - shoulderMid.x) / shoulderWidth,
            headOffsetY: Double(head.y - shoulderMid.y) / shoulderWidth,
            shoulderSlope: shoulderSlope,
            torsoLean: torsoLean,
            faceWidth: observation.faceWidth ?? 0,
            confidence: observation.confidence
        )
    }

    func baseline(
        from observations: [PoseObservation],
        sensitivity: Sensitivity,
        metadata: CalibrationProfile.DeviceMetadata
    ) -> CalibrationProfile? {
        let readings = observations.compactMap(features)
        guard readings.count >= 5 else { return nil }

        return CalibrationProfile(
            createdAt: Date(),
            features: PostureFeatures(
                headOffsetX: average(readings.map(\.headOffsetX)),
                headOffsetY: average(readings.map(\.headOffsetY)),
                shoulderSlope: average(readings.map(\.shoulderSlope)),
                torsoLean: average(readings.map(\.torsoLean)),
                faceWidth: average(readings.map(\.faceWidth)),
                confidence: average(readings.map(\.confidence))
            ),
            sensitivity: sensitivity,
            metadata: metadata
        )
    }

    func evaluate(observations: [PoseObservation], profile: CalibrationProfile) -> PostureReading {
        let readings = observations.compactMap(features)
        guard !readings.isEmpty else {
            return .unknown
        }

        let current = PostureFeatures(
            headOffsetX: average(readings.map(\.headOffsetX)),
            headOffsetY: average(readings.map(\.headOffsetY)),
            shoulderSlope: average(readings.map(\.shoulderSlope)),
            torsoLean: average(readings.map(\.torsoLean)),
            faceWidth: average(readings.map(\.faceWidth)),
            confidence: average(readings.map(\.confidence))
        )

        guard current.confidence >= 0.45 else {
            return PostureReading(
                status: .unknown,
                score: 100,
                primaryIssue: .unknown,
                confidence: current.confidence,
                features: current,
                sampledAt: Date()
            )
        }

        let baseline = profile.features
        let headForwardDelta = max(0, abs(current.headOffsetX - baseline.headOffsetX) - 0.08)
        let headTiltDelta = max(0, abs(current.headOffsetY - baseline.headOffsetY) - 0.10)
        let shoulderDelta = max(0, current.shoulderSlope - baseline.shoulderSlope - 0.05)
        let torsoDelta = max(0, current.torsoLean - baseline.torsoLean - 0.08)
        let faceDelta = baseline.faceWidth > 0 ? max(0, (current.faceWidth - baseline.faceWidth) / baseline.faceWidth) : 0

        let issueScores: [(PostureIssue, Double)] = [
            (.headForward, headForwardDelta * 1.2),
            (.headTilt, headTiltDelta),
            (.shoulderTilt, shoulderDelta),
            (.leaningIn, torsoDelta),
            (.tooClose, faceDelta * 0.55)
        ]

        let strongest = issueScores.max(by: { $0.1 < $1.1 }) ?? (.unknown, 0)
        let drift = clamp(strongest.1, 0, 1)
        let score = Int(clamp((1 - drift) * 100, 0, 100).rounded())

        let status: PostureStatus
        if strongest.1 >= profile.sensitivity.driftThreshold {
            status = .drifting
        } else {
            status = .good
        }

        return PostureReading(
            status: status,
            score: score,
            primaryIssue: strongest.0,
            confidence: current.confidence,
            features: current,
            sampledAt: Date()
        )
    }
}
