import Foundation

final class CalibrationStore {
    private let profileURL: URL
    private let preferencesURL: URL

    init(baseURL: URL? = nil) {
        let baseURL = baseURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosturePal", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        profileURL = baseURL.appendingPathComponent("calibration.json")
        preferencesURL = baseURL.appendingPathComponent("preferences.json")
    }

    func loadProfile() -> CalibrationProfile? {
        guard let data = try? Data(contentsOf: profileURL) else { return nil }
        return try? JSONDecoder.iso8601.decode(CalibrationProfile.self, from: data)
    }

    func saveProfile(_ profile: CalibrationProfile) {
        guard let data = try? JSONEncoder.pretty.encode(profile) else { return }
        try? data.write(to: profileURL, options: [.atomic])
    }

    func clearProfile() {
        try? FileManager.default.removeItem(at: profileURL)
    }

    func loadPreferences() -> AppPreferences {
        guard let data = try? Data(contentsOf: preferencesURL),
              let preferences = try? JSONDecoder.iso8601.decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return preferences
    }

    func savePreferences(_ preferences: AppPreferences) {
        guard let data = try? JSONEncoder.pretty.encode(preferences) else { return }
        try? data.write(to: preferencesURL, options: [.atomic])
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
