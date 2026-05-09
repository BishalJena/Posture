import Foundation

enum PostureStatus: String, Codable, Equatable, Sendable {
    case idle
    case checking
    case good
    case drifting
    case nudge
    case paused
    case unknown
    case needsCalibration
    case cameraDenied
    case cameraUnavailable
}

enum PostureIssue: String, Codable, CaseIterable, Sendable {
    case headForward
    case headTilt
    case shoulderTilt
    case slouching
    case leaningIn
    case tooClose
    case unknown

    var cue: String {
        switch self {
        case .headForward:
            "Bring your head gently back over your shoulders."
        case .headTilt:
            "Let your chin soften level for one breath."
        case .shoulderTilt:
            "Let both shoulders settle evenly."
        case .slouching:
            "Lift through your chest and stack your ribs over your hips."
        case .leaningIn:
            "Bring the screen to you, not you to the screen."
        case .tooClose:
            "Ease back an inch and let your neck relax."
        case .unknown:
            "Tiny reset?"
        }
    }

    var shortLabel: String {
        switch self {
        case .headForward: "Head drift"
        case .headTilt: "Head tilt"
        case .shoulderTilt: "Shoulders"
        case .slouching: "Slouching"
        case .leaningIn: "Leaning"
        case .tooClose: "Distance"
        case .unknown: "Reset"
        }
    }
}

enum Sensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case gentle
    case balanced
    case strict

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gentle: "Gentle"
        case .balanced: "Balanced"
        case .strict: "Strict"
        }
    }

    var driftThreshold: Double {
        switch self {
        case .gentle: 0.34
        case .balanced: 0.26
        case .strict: 0.19
        }
    }
}

struct PoseObservation: Equatable, Sendable {
    var headCenter: CGPoint?
    var leftShoulder: CGPoint?
    var rightShoulder: CGPoint?
    var leftHip: CGPoint?
    var rightHip: CGPoint?
    var faceWidth: Double?
    var confidence: Double

    var hasUsableUpperBody: Bool {
        headCenter != nil && leftShoulder != nil && rightShoulder != nil && confidence >= 0.2
    }
}

struct PostureFeatures: Codable, Equatable, Sendable {
    var headOffsetX: Double
    var headOffsetY: Double
    var shoulderSlope: Double
    var torsoLean: Double
    var neckAngleDeg: Double = 0
    var shoulderAngleDeg: Double = 0
    var torsoLeanAngleDeg: Double = 0
    var upperBodyScale: Double = 0
    var faceWidth: Double
    var confidence: Double

    static let zero = PostureFeatures(
        headOffsetX: 0,
        headOffsetY: 0,
        shoulderSlope: 0,
        torsoLean: 0,
        neckAngleDeg: 0,
        shoulderAngleDeg: 0,
        torsoLeanAngleDeg: 0,
        upperBodyScale: 0,
        faceWidth: 0,
        confidence: 0
    )

    init(
        headOffsetX: Double,
        headOffsetY: Double,
        shoulderSlope: Double,
        torsoLean: Double,
        neckAngleDeg: Double = 0,
        shoulderAngleDeg: Double = 0,
        torsoLeanAngleDeg: Double = 0,
        upperBodyScale: Double = 0,
        faceWidth: Double,
        confidence: Double
    ) {
        self.headOffsetX = headOffsetX
        self.headOffsetY = headOffsetY
        self.shoulderSlope = shoulderSlope
        self.torsoLean = torsoLean
        self.neckAngleDeg = neckAngleDeg
        self.shoulderAngleDeg = shoulderAngleDeg
        self.torsoLeanAngleDeg = torsoLeanAngleDeg
        self.upperBodyScale = upperBodyScale
        self.faceWidth = faceWidth
        self.confidence = confidence
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        headOffsetX = try container.decode(Double.self, forKey: .headOffsetX)
        headOffsetY = try container.decode(Double.self, forKey: .headOffsetY)
        shoulderSlope = try container.decode(Double.self, forKey: .shoulderSlope)
        torsoLean = try container.decode(Double.self, forKey: .torsoLean)
        neckAngleDeg = try container.decodeIfPresent(Double.self, forKey: .neckAngleDeg) ?? 0
        shoulderAngleDeg = try container.decodeIfPresent(Double.self, forKey: .shoulderAngleDeg) ?? 0
        torsoLeanAngleDeg = try container.decodeIfPresent(Double.self, forKey: .torsoLeanAngleDeg) ?? 0
        upperBodyScale = try container.decodeIfPresent(Double.self, forKey: .upperBodyScale) ?? 0
        faceWidth = try container.decode(Double.self, forKey: .faceWidth)
        confidence = try container.decode(Double.self, forKey: .confidence)
    }
}

struct CalibrationProfile: Codable, Equatable, Sendable {
    struct DeviceMetadata: Codable, Equatable, Sendable {
        var deviceModel: String
        var cameraName: String
    }

    var createdAt: Date
    var features: PostureFeatures
    var sensitivity: Sensitivity
    var metadata: DeviceMetadata
    var detectorMetrics: [String: Double]?

    init(
        createdAt: Date,
        features: PostureFeatures,
        sensitivity: Sensitivity,
        metadata: DeviceMetadata,
        detectorMetrics: [String: Double]? = nil
    ) {
        self.createdAt = createdAt
        self.features = features
        self.sensitivity = sensitivity
        self.metadata = metadata
        self.detectorMetrics = detectorMetrics
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        features = try container.decode(PostureFeatures.self, forKey: .features)
        sensitivity = try container.decode(Sensitivity.self, forKey: .sensitivity)
        metadata = try container.decodeIfPresent(DeviceMetadata.self, forKey: .metadata)
            ?? DeviceMetadata(deviceModel: "Unknown Device", cameraName: "Unknown Camera")
        detectorMetrics = try container.decodeIfPresent([String: Double].self, forKey: .detectorMetrics)
    }
}

struct PostureReading: Equatable, Sendable {
    var status: PostureStatus
    var score: Int
    var primaryIssue: PostureIssue
    var confidence: Double
    var features: PostureFeatures
    var sampledAt: Date

    static let unknown = PostureReading(
        status: .unknown,
        score: 100,
        primaryIssue: .unknown,
        confidence: 0,
        features: .zero,
        sampledAt: Date()
    )
}

struct Nudge: Equatable, Sendable {
    var issue: PostureIssue
    var title: String
    var cue: String
    var createdAt: Date
}

struct AppPreferences: Codable, Equatable, Sendable {
    var samplingIntervalSeconds: TimeInterval = 180
    var sampleDurationSeconds: TimeInterval = 3
    var snoozeSeconds: TimeInterval = 1_800
    var sensitivity: Sensitivity = .gentle
}
