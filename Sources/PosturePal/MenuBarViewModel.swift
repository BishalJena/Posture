import Foundation
import SwiftUI

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var state: PostureStatus = .idle
    @Published var latestReading: PostureReading = .unknown
    @Published var activeNudge: Nudge?
    @Published var profile: CalibrationProfile?
    @Published var preferences: AppPreferences
    @Published var isCalibrating = false
    @Published var lastMessage = "Ready when you are."

    private let camera = CameraSampler()
    private let processor = PostureProcessor()
    private let policy = NudgePolicy()
    private let store = CalibrationStore()
    private var monitorTask: Task<Void, Never>?
    private let deviceModel = ProcessInfo.processInfo.hostName

    init() {
        preferences = store.loadPreferences()
        profile = store.loadProfile()
        if profile == nil {
            state = .needsCalibration
            lastMessage = "Calibrate once to make posture checks personal."
        }
        startMonitoring()
    }

    private func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            await self?.monitorLoop()
        }
    }

    func calibrate() {
        isCalibrating = true
        state = .checking
        lastMessage = "Sit in your preferred posture for about 15 seconds."

        Task {
            do {
                let observations = try await sampleObservations(duration: 15)
                let metadata = CalibrationProfile.DeviceMetadata(
                    deviceModel: deviceModel,
                    cameraName: camera.cameraName
                )
                guard var newProfile = processor.baseline(
                    from: observations,
                    sensitivity: preferences.sensitivity,
                    metadata: metadata
                ) else {
                    state = .unknown
                    lastMessage = "I could not see enough of your upper body. Try again with your head and shoulders visible."
                    isCalibrating = false
                    return
                }
                newProfile.sensitivity = preferences.sensitivity
                store.saveProfile(newProfile)
                profile = newProfile
                policy.resetAll()
                activeNudge = nil
                state = .good
                lastMessage = "Calibration saved. I’ll keep it quiet unless you drift."
            } catch CameraSamplerError.denied {
                state = .cameraDenied
                lastMessage = "Camera access is needed for local posture checks."
            } catch {
                state = .cameraUnavailable
                lastMessage = "The camera is unavailable right now."
            }
            isCalibrating = false
        }
    }

    func pause() {
        state = .paused
        activeNudge = nil
        lastMessage = "Paused."
    }

    func resume() {
        state = profile == nil ? .needsCalibration : .idle
        lastMessage = profile == nil ? "Calibrate once to begin." : "Back on."
    }

    func snooze() {
        policy.snooze(seconds: preferences.snoozeSeconds)
        activeNudge = nil
        state = .idle
        lastMessage = "Snoozed for 30 minutes."
    }

    func markFixed() {
        policy.resetAfterFix()
        activeNudge = nil
        state = .good
        lastMessage = "Nice, that’s the reset."
    }

    func resetCalibration() {
        store.clearProfile()
        profile = nil
        activeNudge = nil
        policy.resetAll()
        state = .needsCalibration
        lastMessage = "Calibration cleared."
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
    }

    private func monitorLoop() async {
        while !Task.isCancelled {
            if state != .paused, let profile {
                await runOneCheck(profile: profile)
            }

            let interval = UInt64(preferences.samplingIntervalSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: interval)
        }
    }

    private func runOneCheck(profile: CalibrationProfile) async {
        state = .checking
        lastMessage = "Checking quietly..."

        do {
            let observations = try await sampleObservations(duration: preferences.sampleDurationSeconds)
            let reading = processor.evaluate(observations: observations, profile: profile)
            latestReading = reading

            if let nudge = policy.evaluate(reading) {
                activeNudge = nudge
                state = .nudge
                lastMessage = nudge.cue
            } else {
                state = reading.status
                lastMessage = message(for: reading)
            }
        } catch CameraSamplerError.denied {
            state = .cameraDenied
            lastMessage = "Camera access is needed for local posture checks."
        } catch {
            state = .cameraUnavailable
            lastMessage = "The camera is unavailable right now."
        }
    }

    private func sampleObservations(duration: TimeInterval) async throws -> [PoseObservation] {
        try await camera.sampleObservations(duration: duration)
    }

    private func message(for reading: PostureReading) -> String {
        switch reading.status {
        case .good:
            "Posture looks settled."
        case .drifting:
            "\(reading.primaryIssue.shortLabel) is drifting a bit."
        case .unknown:
            "I could not get a confident posture read."
        default:
            "Ready."
        }
    }
}
