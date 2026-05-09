#!/usr/bin/env swift

import Foundation
import Vision
import CoreGraphics

struct PoseObservation {
    var headCenter: CGPoint?
    var leftShoulder: CGPoint?
    var rightShoulder: CGPoint?
    var leftHip: CGPoint?
    var rightHip: CGPoint?
    var faceWidth: Double?
    var confidence: Double
}

struct PostureFeatures {
    var headOffsetX: Double
    var headOffsetY: Double
    var shoulderSlope: Double
    var torsoLean: Double
    var faceWidth: Double
    var confidence: Double
}

func recognizedPoint(
    _ name: VNHumanBodyPoseObservation.JointName,
    in observation: VNHumanBodyPoseObservation
) -> VNRecognizedPoint? {
    guard let point = try? observation.recognizedPoint(name), point.confidence >= 0.15 else {
        return nil
    }
    return point
}

func faceCenter(_ face: VNFaceObservation?) -> CGPoint? {
    guard let box = face?.boundingBox else { return nil }
    return CGPoint(x: box.midX, y: box.midY)
}

func estimate(from imageURL: URL) -> PoseObservation {
    let bodyRequest = VNDetectHumanBodyPoseRequest()
    let faceRequest = VNDetectFaceRectanglesRequest()
    let handler = VNImageRequestHandler(url: imageURL, options: [:])

    do {
        try handler.perform([bodyRequest, faceRequest])
    } catch {
        return PoseObservation(confidence: 0)
    }

    let body = bodyRequest.results?.max(by: { lhs, rhs in
        let names: [VNHumanBodyPoseObservation.JointName] = [.nose, .neck, .leftShoulder, .rightShoulder, .leftHip, .rightHip]
        let l = names.compactMap { try? lhs.recognizedPoint($0).confidence }.reduce(0, +)
        let r = names.compactMap { try? rhs.recognizedPoint($0).confidence }.reduce(0, +)
        return l < r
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

func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
    let dx = Double(a.x - b.x)
    let dy = Double(a.y - b.y)
    return (dx * dx + dy * dy).squareRoot()
}

func features(from observation: PoseObservation) -> PostureFeatures? {
    guard let head = observation.headCenter,
          let leftShoulder = observation.leftShoulder,
          let rightShoulder = observation.rightShoulder else {
        return nil
    }

    let shoulderMid = CGPoint(
        x: (leftShoulder.x + rightShoulder.x) / 2,
        y: (leftShoulder.y + rightShoulder.y) / 2
    )
    let shoulderWidth = max(distance(leftShoulder, rightShoulder), 0.001)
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

func driftScore(baseline: PostureFeatures, current: PostureFeatures) -> (Double, String) {
    let headForwardDelta = max(0, abs(current.headOffsetX - baseline.headOffsetX) - 0.08)
    let headTiltDelta = max(0, abs(current.headOffsetY - baseline.headOffsetY) - 0.10)
    let shoulderDelta = max(0, current.shoulderSlope - baseline.shoulderSlope - 0.05)
    let torsoDelta = max(0, current.torsoLean - baseline.torsoLean - 0.08)
    let faceDelta = baseline.faceWidth > 0 ? max(0, (current.faceWidth - baseline.faceWidth) / baseline.faceWidth) : 0

    let issues: [(String, Double)] = [
        ("headForward", headForwardDelta * 1.2),
        ("headTilt", headTiltDelta),
        ("shoulderTilt", shoulderDelta),
        ("leaningIn", torsoDelta),
        ("tooClose", faceDelta * 0.55)
    ]
    let strongest = issues.max(by: { $0.1 < $1.1 }) ?? ("unknown", 0)
    return (min(max(strongest.1, 0), 1), strongest.0)
}

func printFeatures(_ label: String, _ features: PostureFeatures) {
    print("\(label):")
    print("  confidence: \(String(format: "%.2f", features.confidence))")
    print("  headOffsetX: \(String(format: "%.3f", features.headOffsetX))")
    print("  headOffsetY: \(String(format: "%.3f", features.headOffsetY))")
    print("  shoulderSlope: \(String(format: "%.3f", features.shoulderSlope))")
    print("  torsoLean: \(String(format: "%.3f", features.torsoLean))")
    print("  faceWidth: \(String(format: "%.3f", features.faceWidth))")
}

let args = CommandLine.arguments
guard args.count == 3 else {
    print("Usage: swift scripts/check-posture.swift <baseline_image> <test_image>")
    exit(1)
}

let baselineURL = URL(fileURLWithPath: args[1])
let testURL = URL(fileURLWithPath: args[2])

let baselineObs = estimate(from: baselineURL)
let testObs = estimate(from: testURL)

guard let baseline = features(from: baselineObs) else {
    print("Could not detect enough baseline landmarks.")
    exit(2)
}
guard let test = features(from: testObs) else {
    print("Could not detect enough test landmarks.")
    exit(3)
}

printFeatures("Baseline", baseline)
printFeatures("Test", test)

let (drift, issue) = driftScore(baseline: baseline, current: test)
let score = Int(((1.0 - drift) * 100.0).rounded())
print("")
print("Result:")
print("  drift: \(String(format: "%.3f", drift))")
print("  score: \(score)")
print("  primaryIssue: \(issue)")
print("  verdict: \(drift >= 0.26 ? "DRIFTING" : "GOOD")")
