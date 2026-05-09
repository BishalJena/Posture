import Testing
import Foundation
@testable import PosturePal

struct NudgePolicyTests {
    @Test
    func nudgeRequiresSustainedDrift() {
        let policy = NudgePolicy()
        let now = Date()
        let drift = reading(status: .drifting, issue: .headForward)

        #expect(policy.evaluate(drift, now: now) == nil)
        #expect(policy.evaluate(drift, now: now.addingTimeInterval(180)) != nil)
    }

    @Test
    func snoozeSuppressesNudges() {
        let policy = NudgePolicy()
        let now = Date()
        let drift = reading(status: .drifting, issue: .headTilt)

        _ = policy.evaluate(drift, now: now)
        _ = policy.evaluate(drift, now: now.addingTimeInterval(180))
        policy.snooze(seconds: 1_800, now: now.addingTimeInterval(181))

        #expect(policy.evaluate(drift, now: now.addingTimeInterval(600)) == nil)
        #expect(policy.evaluate(drift, now: now.addingTimeInterval(1_950)) == nil)
        #expect(policy.evaluate(drift, now: now.addingTimeInterval(2_130)) == nil)
        #expect(policy.evaluate(drift, now: now.addingTimeInterval(2_310)) != nil)
    }

    private func reading(status: PostureStatus, issue: PostureIssue) -> PostureReading {
        PostureReading(
            status: status,
            score: status == .drifting ? 62 : 96,
            primaryIssue: issue,
            confidence: 0.9,
            features: .zero,
            sampledAt: Date()
        )
    }
}
