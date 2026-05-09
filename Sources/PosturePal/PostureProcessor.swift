import Foundation

final class PostureProcessor {
    private let minimumConfidence = 0.2

    func features(from observation: PoseObservation) -> PostureFeatures? {
        guard observation.confidence >= minimumConfidence else {
            return nil
        }

        guard let head = observation.headCenter,
              let leftShoulder = observation.leftShoulder,
              let rightShoulder = observation.rightShoulder else {
            if let faceWidth = observation.faceWidth, faceWidth > 0 {
                return PostureFeatures(
                    headOffsetX: 0,
                    headOffsetY: 0,
                    shoulderSlope: 0,
                    torsoLean: 0,
                    faceWidth: faceWidth,
                    confidence: max(observation.confidence, 0.5)
                )
            }
            return nil
        }

        let shoulderMid = CGPoint(
            x: (leftShoulder.x + rightShoulder.x) / 2,
            y: (leftShoulder.y + rightShoulder.y) / 2
        )
        let shoulderWidth = max(leftShoulder.distance(to: rightShoulder), 0.001)
        let shoulderSlope = abs(Double(rightShoulder.y - leftShoulder.y)) / shoulderWidth
        let shoulderAngleDeg = abs(Double(rightShoulder.y - leftShoulder.y)).atan2Degrees(
            over: abs(Double(rightShoulder.x - leftShoulder.x))
        )

        var torsoLean = 0.0
        var torsoLeanAngleDeg = 0.0
        if let leftHip = observation.leftHip, let rightHip = observation.rightHip {
            let hipMid = CGPoint(x: (leftHip.x + rightHip.x) / 2, y: (leftHip.y + rightHip.y) / 2)
            torsoLean = abs(Double(shoulderMid.x - hipMid.x)) / shoulderWidth
            torsoLeanAngleDeg = abs(Double(shoulderMid.x - hipMid.x)).atan2Degrees(
                over: abs(Double(shoulderMid.y - hipMid.y))
            )
        }
        let neckAngleDeg = abs(Double(head.x - shoulderMid.x)).atan2Degrees(
            over: abs(Double(head.y - shoulderMid.y))
        )

        return PostureFeatures(
            headOffsetX: Double(head.x - shoulderMid.x) / shoulderWidth,
            headOffsetY: Double(head.y - shoulderMid.y) / shoulderWidth,
            shoulderSlope: shoulderSlope,
            torsoLean: torsoLean,
            neckAngleDeg: neckAngleDeg,
            shoulderAngleDeg: shoulderAngleDeg,
            torsoLeanAngleDeg: torsoLeanAngleDeg,
            upperBodyScale: shoulderWidth,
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
                neckAngleDeg: average(readings.map(\.neckAngleDeg)),
                shoulderAngleDeg: average(readings.map(\.shoulderAngleDeg)),
                torsoLeanAngleDeg: average(readings.map(\.torsoLeanAngleDeg)),
                upperBodyScale: average(readings.map(\.upperBodyScale)),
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
            return PostureReading(
                status: .good,
                score: 100,
                primaryIssue: .unknown,
                confidence: 0,
                features: .zero,
                sampledAt: Date()
            )
        }

        let current = PostureFeatures(
            headOffsetX: average(readings.map(\.headOffsetX)),
            headOffsetY: average(readings.map(\.headOffsetY)),
            shoulderSlope: average(readings.map(\.shoulderSlope)),
            torsoLean: average(readings.map(\.torsoLean)),
            neckAngleDeg: average(readings.map(\.neckAngleDeg)),
            shoulderAngleDeg: average(readings.map(\.shoulderAngleDeg)),
            torsoLeanAngleDeg: average(readings.map(\.torsoLeanAngleDeg)),
            upperBodyScale: average(readings.map(\.upperBodyScale)),
            faceWidth: average(readings.map(\.faceWidth)),
            confidence: average(readings.map(\.confidence))
        )

        guard current.confidence >= minimumConfidence else {
            return PostureReading(
                status: .good,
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
        let neckAngleDelta = max(0, current.neckAngleDeg - baseline.neckAngleDeg - 8)
        let shoulderAngleDelta = max(0, current.shoulderAngleDeg - baseline.shoulderAngleDeg - 4)
        let torsoAngleDelta = max(0, current.torsoLeanAngleDeg - baseline.torsoLeanAngleDeg - 6)
        let faceDelta = baseline.faceWidth > 0 ? max(0, (current.faceWidth - baseline.faceWidth) / baseline.faceWidth) : 0
        let bodyScaleDelta = baseline.upperBodyScale > 0
            ? max(0, (current.upperBodyScale - baseline.upperBodyScale) / baseline.upperBodyScale)
            : 0
        let absoluteFaceScore = current.faceWidth >= 0.34 ? (current.faceWidth - 0.26) * 2.8 : 0
        let absoluteBodyScaleScore = current.upperBodyScale >= 0.36 ? (current.upperBodyScale - 0.28) * 2.2 : 0
        let relativeCloseScore = max(faceDelta, bodyScaleDelta) >= 0.10
            ? max(max(faceDelta * 1.8, bodyScaleDelta * 1.5), 0.30)
            : 0
        let tooCloseScore = max(relativeCloseScore, absoluteFaceScore, absoluteBodyScaleScore)

        let issueScores: [(PostureIssue, Double)] = [
            (.headForward, max(headForwardDelta * 1.2, neckAngleDelta / 20)),
            (.headTilt, headTiltDelta),
            (.shoulderTilt, max(shoulderDelta, shoulderAngleDelta / 15)),
            (.slouching, max(torsoDelta * 1.15, torsoAngleDelta / 18)),
            (.leaningIn, torsoDelta),
            (.tooClose, tooCloseScore)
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
