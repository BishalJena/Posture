import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var state: PostureStatus = .idle
    @Published var latestReading: PostureReading = .unknown
    @Published var activeNudge: Nudge?
    @Published var profile: CalibrationProfile?
    @Published var preferences: AppPreferences
    @Published var isCalibrating = false
    @Published var lastMessage = "Ready when you are."

    private let detector = DetectorService()
    private let cameraSampler = CameraSampler()
    private let postureProcessor = PostureProcessor()
    private let policy = NudgePolicy()
    private let store = CalibrationStore()
    private var monitorTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var recoveryGoodStreak = 0
    private var hasShownGoodNotificationForCurrentRecovery = false
    private let deviceModel = ProcessInfo.processInfo.hostName
    private var isDemoMode = false
    private var demoBaseline: DemoBaseline?

    private struct DemoBaseline {
        var faceX: Double
        var faceY: Double
        var faceWidth: Double
        var shoulderSlope: Double
        var torsoLean: Double
        var neckAngle: Double
        var hasBody: Bool
    }

    init() {
        preferences = store.loadPreferences()
        profile = store.loadProfile()
        if profile == nil || profile?.detectorMetrics == nil || profile?.detectorMetrics?["demo"] == 1 {
            activateDemoMode(message: "Camera demo ready. Sit centered in front of your MacBook.")
        }
        requestNudgeNotificationPermission()
        startMonitoring()
    }

    private func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            await self?.monitorLoop()
        }
    }

    private func restartMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        startMonitoring()
    }

    func calibrate() {
        stopRecoveryMode()
        isCalibrating = true
        state = .checking
        lastMessage = "Sit in your preferred posture for a few seconds."

        Task {
            do {
                let calibration = try await detector.calibrate(duration: 8)
                let metadata = CalibrationProfile.DeviceMetadata(
                    deviceModel: deviceModel,
                    cameraName: "MediaPipe Camera"
                )
                let newProfile = CalibrationProfile(
                    createdAt: Date(),
                    features: .zero,
                    sensitivity: preferences.sensitivity,
                    metadata: metadata,
                    detectorMetrics: calibration.metrics
                )
                store.saveProfile(newProfile)
                profile = newProfile
                policy.resetAll()
                activeNudge = nil
                state = .good
                lastMessage = "Calibration saved. I’ll keep it quiet unless you drift."
            } catch DetectorServiceError.missingBaseline {
                activateDemoMode(message: "Using generalized camera baseline.")
            } catch {
                activateDemoMode(message: "MediaPipe unavailable. Using generalized camera baseline.")
            }
            isCalibrating = false
        }
    }

    func pause() {
        stopRecoveryMode()
        state = .paused
        activeNudge = nil
        lastMessage = "Paused."
    }

    func resume() {
        state = profile == nil ? .needsCalibration : .idle
        lastMessage = profile == nil ? "Calibrate once to begin." : "Back on."
    }

    func snooze() {
        stopRecoveryMode()
        policy.snooze(seconds: preferences.snoozeSeconds)
        activeNudge = nil
        state = .idle
        lastMessage = "Snoozed for 30 minutes."
    }

    func markFixed() {
        stopRecoveryMode()
        policy.resetAfterFix()
        activeNudge = nil
        state = .good
        lastMessage = "Nice, that’s the reset."
    }

    func resetCalibration() {
        stopRecoveryMode()
        store.clearProfile()
        activeNudge = nil
        policy.resetAll()
        activateDemoMode(message: "Camera demo ready. Sit centered in front of your MacBook.")
    }

    func updateSensitivity(_ sensitivity: Sensitivity) {
        preferences.sensitivity = sensitivity
        store.savePreferences(preferences)
        if var profile {
            profile.sensitivity = sensitivity
            self.profile = profile
            store.saveProfile(profile)
        }
    }

    func updateSamplingInterval(_ interval: TimeInterval) {
        preferences.samplingIntervalSeconds = interval
        store.savePreferences(preferences)
        restartMonitoring()
    }

    private func monitorLoop() async {
        while !Task.isCancelled {
            if state != .paused, recoveryTask == nil, let profile {
                await runOneCheck(profile: profile)
            }

            let seconds = isDemoMode ? 5 : preferences.samplingIntervalSeconds
            let interval = UInt64(seconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: interval)
        }
    }

    private func runOneCheck(profile: CalibrationProfile) async {
        state = .checking
        lastMessage = "Checking quietly..."

        if isDemoMode {
            await handleDemoReading(profile: profile)
            return
        }

        do {
            let reading = try await detector.sample(duration: preferences.sampleDurationSeconds, profile: profile)
            latestReading = reading

            if let nudge = policy.evaluate(reading) {
                activeNudge = nudge
                state = .nudge
                lastMessage = "Fix your posture."
                hasShownGoodNotificationForCurrentRecovery = false
                triggerAutomaticNudge()
                beginRecoveryMode(profile: profile)
            } else {
                state = reading.status
                lastMessage = message(for: reading)
            }
        } catch DetectorServiceError.missingBaseline {
            activateDemoMode(message: "Using generalized camera baseline.")
            if let demoProfile = self.profile {
                await handleDemoReading(profile: demoProfile)
            }
        } catch {
            activateDemoMode(message: "MediaPipe unavailable. Using generalized camera baseline.")
            if let demoProfile = self.profile {
                await handleDemoReading(profile: demoProfile)
            }
        }
    }

    private func beginRecoveryMode(profile: CalibrationProfile) {
        stopRecoveryMode()
        recoveryGoodStreak = 0

        recoveryTask = Task { [weak self] in
            guard let self else { return }
            do {
                let readings = try detector.stream(profile: profile)
                for try await reading in readings {
                    guard !Task.isCancelled else { break }
                    handleRecoveryReading(reading)
                }
            } catch DetectorServiceError.missingBaseline {
                self.recoveryTask = nil
                self.state = .needsCalibration
                self.lastMessage = "Please recalibrate for the MediaPipe detector."
            } catch {
                self.recoveryTask = nil
                self.lastMessage = error.localizedDescription
            }
        }
    }

    private func handleRecoveryReading(_ reading: PostureReading) {
        latestReading = reading

        if reading.status == .good {
            recoveryGoodStreak += 1
            if recoveryGoodStreak >= 8 {
                stopRecoveryMode()
                policy.resetAfterFix()
                activeNudge = nil
                state = .good
                lastMessage = "Hey, good posture."
                if !hasShownGoodNotificationForCurrentRecovery {
                    triggerGoodPostureNotice()
                    hasShownGoodNotificationForCurrentRecovery = true
                }
            }
        } else {
            recoveryGoodStreak = 0
            if var nudge = activeNudge {
                nudge.cue = "Fix your posture."
                activeNudge = nudge
            }
            state = .nudge
            lastMessage = "Fix your posture."
        }
    }

    private func stopRecoveryMode() {
        recoveryTask?.cancel()
        recoveryTask = nil
        recoveryGoodStreak = 0
    }

    private func activateDemoMode(message: String) {
        isDemoMode = true
        demoBaseline = nil
        let demoProfile = CalibrationProfile(
            createdAt: Date(),
            features: generalizedSittingBaseline(),
            sensitivity: preferences.sensitivity,
            metadata: CalibrationProfile.DeviceMetadata(
                deviceModel: deviceModel,
                cameraName: cameraSampler.cameraName
            ),
            detectorMetrics: ["demo": 1]
        )
        profile = demoProfile
        state = .good
        lastMessage = message
    }

    private func generalizedSittingBaseline() -> PostureFeatures {
        PostureFeatures(
            headOffsetX: 0,
            headOffsetY: 1.2,
            shoulderSlope: 0.03,
            torsoLean: 0.05,
            neckAngleDeg: 10,
            shoulderAngleDeg: 2,
            torsoLeanAngleDeg: 5,
            upperBodyScale: 0.24,
            faceWidth: 0.13,
            confidence: 0.8
        )
    }

    private func handleDemoReading(profile: CalibrationProfile) async {
        do {
            let observations = try await cameraSampler.sampleObservations(duration: 2.0)
            let reading = demoReading(from: observations, profile: profile)
            latestReading = reading

            if reading.confidence == 0 {
                activeNudge = nil
                state = .good
                lastMessage = "Camera demo: keep your head and shoulders in frame."
                return
            }

            if reading.status == .drifting {
                activeNudge = Nudge(
                    issue: reading.primaryIssue,
                    title: "\(reading.primaryIssue.shortLabel) detected",
                    cue: reading.primaryIssue.cue,
                    createdAt: Date()
                )
                state = .nudge
                lastMessage = "Camera demo: \(reading.primaryIssue.shortLabel) detected."
            } else {
                activeNudge = nil
                state = .good
                lastMessage = "Camera demo: good posture."
            }
        } catch CameraSamplerError.denied {
            state = .cameraDenied
            lastMessage = "Allow camera access to run the posture demo."
        } catch {
            state = .cameraUnavailable
            lastMessage = "Camera demo unavailable: \(error.localizedDescription)"
        }
    }

    private func demoReading(from observations: [PoseObservation], profile: CalibrationProfile) -> PostureReading {
        let headXs = observations.compactMap { $0.headCenter.map { Double($0.x) } }
        let headYs = observations.compactMap { $0.headCenter.map { Double($0.y) } }
        let faceWidths = observations.compactMap { $0.faceWidth }.filter { $0 > 0 }
        let processed = observations.compactMap { postureProcessor.features(from: $0) }
        let bodyFeatures = processed.filter { $0.upperBodyScale > 0 }

        guard !faceWidths.isEmpty || !headXs.isEmpty || !bodyFeatures.isEmpty else {
            return PostureReading(
                status: .good,
                score: observations.isEmpty ? 72 : 82,
                primaryIssue: .unknown,
                confidence: observations.isEmpty ? 0.1 : 0.25,
                features: .zero,
                sampledAt: Date()
            )
        }

        let faceX = headXs.isEmpty ? (demoBaseline?.faceX ?? 0.5) : average(headXs)
        let faceY = headYs.isEmpty ? (demoBaseline?.faceY ?? 0.6) : average(headYs)
        let faceW = faceWidths.isEmpty ? (demoBaseline?.faceWidth ?? 0.18) : average(faceWidths)
        let hasBody = !bodyFeatures.isEmpty
        let shoulderSlope = hasBody ? average(bodyFeatures.map(\.shoulderSlope)) : 0
        let torsoLean = hasBody ? average(bodyFeatures.map(\.torsoLean)) : 0
        let neckAngle = hasBody ? average(bodyFeatures.map(\.neckAngleDeg)) : 0
        let confidence = max(processed.isEmpty ? 0.5 : average(processed.map(\.confidence)), 0.4)

        if demoBaseline == nil {
            demoBaseline = DemoBaseline(
                faceX: faceX,
                faceY: faceY,
                faceWidth: faceW,
                shoulderSlope: shoulderSlope,
                torsoLean: torsoLean,
                neckAngle: max(neckAngle, 12),
                hasBody: hasBody
            )
        }
        let baseline = demoBaseline!

        let dxFace = abs(faceX - baseline.faceX)
        // Vision uses bottom-left origin: face moving DOWN in the image lowers y, which means slouch.
        let dyFace = max(0, baseline.faceY - faceY)
        let dwFace = baseline.faceWidth > 1e-6 ? (faceW - baseline.faceWidth) / baseline.faceWidth : 0

        let leaningInScore = max(0, dwFace / 0.18)
        let slouchScoreFace = max(0, dyFace / 0.07)
        let headTiltScore = max(0, (dxFace - 0.04) / 0.12)
        let neckForwardScoreBody = hasBody ? max(0, (neckAngle - max(baseline.neckAngle, 14)) / 22) : 0
        let slouchScoreBody = hasBody ? max(0, (torsoLean - max(baseline.torsoLean, 0.10)) / 0.30) : 0
        let shoulderTiltScore = hasBody ? max(0, (shoulderSlope - max(baseline.shoulderSlope, 0.06)) / 0.20) : 0

        let issueScores: [(PostureIssue, Double)] = [
            (.tooClose, leaningInScore),
            (.headForward, max(neckForwardScoreBody, slouchScoreFace * 0.7)),
            (.slouching, max(slouchScoreBody, slouchScoreFace)),
            (.headTilt, headTiltScore),
            (.shoulderTilt, shoulderTiltScore),
            (.leaningIn, leaningInScore * 0.6)
        ]

        let strongest = issueScores.max(by: { $0.1 < $1.1 }) ?? (.unknown, 0)
        let drift = clamp(strongest.1, 0, 1)
        let score = Int(clamp(100 - drift * 65, 35, 100).rounded())
        let driftThreshold = profile.sensitivity.driftThreshold
        let status: PostureStatus = drift >= driftThreshold ? .drifting : .good

        if status == .good {
            let alpha = 0.06
            demoBaseline = DemoBaseline(
                faceX: baseline.faceX * (1 - alpha) + faceX * alpha,
                faceY: baseline.faceY * (1 - alpha) + faceY * alpha,
                faceWidth: baseline.faceWidth * (1 - alpha) + faceW * alpha,
                shoulderSlope: baseline.shoulderSlope * (1 - alpha) + shoulderSlope * alpha,
                torsoLean: baseline.torsoLean * (1 - alpha) + torsoLean * alpha,
                neckAngle: baseline.neckAngle * (1 - alpha) + neckAngle * alpha,
                hasBody: baseline.hasBody || hasBody
            )
        }

        return PostureReading(
            status: status,
            score: score,
            primaryIssue: status == .drifting ? strongest.0 : .unknown,
            confidence: confidence,
            features: .zero,
            sampledAt: Date()
        )
    }

    private func requestNudgeNotificationPermission() {
        guard canUseUserNotifications else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func triggerAutomaticNudge() {
        guard canUseUserNotifications else { return }
        let center = UNUserNotificationCenter.current()
        let request = UNNotificationRequest(
            identifier: "posturepal.nudge",
            content: {
                let content = UNMutableNotificationContent()
                content.title = "Fix your posture."
                content.body = "Take a quick posture reset."
                content.sound = nil
                return content
            }(),
            trigger: nil
        )
        center.add(request)
    }

    private func triggerGoodPostureNotice() {
        guard canUseUserNotifications else { return }
        let center = UNUserNotificationCenter.current()
        let request = UNNotificationRequest(
            identifier: "posturepal.good",
            content: {
                let content = UNMutableNotificationContent()
                content.title = "Hey, good posture."
                content.body = "Nice correction."
                content.sound = nil
                return content
            }(),
            trigger: nil
        )
        center.add(request)
    }

    private var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    private func message(for reading: PostureReading) -> String {
        switch reading.status {
        case .good:
            "Hey, good posture."
        case .drifting:
            "Fix your posture."
        case .unknown:
            "Still settling confidence. Keep your head and shoulders in frame."
        default:
            "Ready."
        }
    }
}
