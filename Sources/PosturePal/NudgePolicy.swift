import Foundation

final class NudgePolicy {
    private var driftStreak = 0
    private var goodStreak = 0
    private var snoozedUntil: Date?
    private var lastNudgeAt: Date?

    func evaluate(_ reading: PostureReading, now: Date = Date()) -> Nudge? {
        if let snoozedUntil, snoozedUntil > now {
            return nil
        }

        switch reading.status {
        case .drifting:
            driftStreak += 1
            goodStreak = 0
        case .good:
            goodStreak += 1
            if goodStreak >= 1 {
                driftStreak = 0
            }
        default:
            return nil
        }

        guard driftStreak >= 2 else { return nil }

        if let lastNudgeAt, now.timeIntervalSince(lastNudgeAt) < 600 {
            return nil
        }

        lastNudgeAt = now
        return Nudge(
            issue: reading.primaryIssue,
            title: title(for: reading.primaryIssue),
            cue: reading.primaryIssue.cue,
            createdAt: now
        )
    }

    func snooze(seconds: TimeInterval, now: Date = Date()) {
        snoozedUntil = now.addingTimeInterval(seconds)
        driftStreak = 0
    }

    func resetAfterFix(now: Date = Date()) {
        driftStreak = 0
        goodStreak = 1
        // Back off briefly after a user dismisses a nudge as fixed.
        lastNudgeAt = now
    }

    func resetAll() {
        driftStreak = 0
        goodStreak = 0
        snoozedUntil = nil
        lastNudgeAt = nil
    }

    private func title(for issue: PostureIssue) -> String {
        switch issue {
        case .headForward: "Head drifted forward"
        case .headTilt: "Small head reset"
        case .shoulderTilt: "Shoulders look uneven"
        case .slouching: "Slouching detected"
        case .leaningIn: "You moved toward the screen"
        case .tooClose: "A little close"
        case .unknown: "Tiny reset?"
        }
    }
}
