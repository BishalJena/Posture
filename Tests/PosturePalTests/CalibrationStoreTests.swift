import Testing
import Foundation
@testable import PosturePal

struct CalibrationStoreTests {
    @Test
    func profileRoundTripAndReset() throws {
        let baseURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CalibrationStore(baseURL: baseURL)
        let profile = CalibrationProfile(
            createdAt: Date(timeIntervalSince1970: 100),
            features: PostureFeatures(
                headOffsetX: 0.1,
                headOffsetY: 0.2,
                shoulderSlope: 0.03,
                torsoLean: 0.02,
                faceWidth: 0.2,
                confidence: 0.9
            ),
            sensitivity: .balanced,
            metadata: .init(deviceModel: "TestMac", cameraName: "TestCam")
        )

        store.saveProfile(profile)
        #expect(store.loadProfile() == profile)

        store.clearProfile()
        #expect(store.loadProfile() == nil)
    }

    @Test
    func preferencesRoundTrip() {
        let baseURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CalibrationStore(baseURL: baseURL)
        var preferences = AppPreferences()
        preferences.sensitivity = .strict
        preferences.samplingIntervalSeconds = 240
        preferences.sampleDurationSeconds = 4

        store.savePreferences(preferences)
        #expect(store.loadPreferences() == preferences)
    }
}
