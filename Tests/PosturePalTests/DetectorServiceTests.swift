import Foundation
import Testing
@testable import PosturePal

struct DetectorServiceTests {
    @Test
    func detectorReadingMapsDriftingIssue() throws {
        let json = """
        {"type":"reading","status":"drifting","score":42,"primaryIssue":"tooClose","confidence":1.0,"personVisible":true,"metrics":{"distance_score":42}}
        """.data(using: .utf8)!

        let reading = try JSONDecoder().decode(DetectorReading.self, from: json).postureReading()

        #expect(reading.status == .drifting)
        #expect(reading.primaryIssue == .tooClose)
        #expect(reading.score == 42)
    }

    @Test
    func absentDetectorReadingIsNeutral() throws {
        let json = """
        {"type":"reading","status":"absent","score":100,"primaryIssue":"unknown","confidence":0.0,"personVisible":false,"metrics":{}}
        """.data(using: .utf8)!

        let reading = try JSONDecoder().decode(DetectorReading.self, from: json).postureReading()

        #expect(reading.status == .good)
        #expect(reading.primaryIssue == .unknown)
        #expect(reading.score == 100)
    }
}
