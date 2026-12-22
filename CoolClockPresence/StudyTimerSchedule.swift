#if os(macOS)
import Foundation

/// The Mac countdown and the reminders use the same deadlines, including after sleep.
struct StudyTimerSchedule {
    struct Block {
        let start: Date
        let end: Date
        let studySecondsAfter: Int
        let reminderTitle: String
    }

    let blocks: [Block]

    init(
        startingAt now: Date,
        studyBlocks: [Int],
        studySecondsRemaining: Int,
        breakSecondsRemaining: Int,
        breakMinutes: Int
    ) {
        // Work backwards so only the first remaining block can be partially finished.
        var remaining = studySecondsRemaining
        var durations: [Int] = []
        for minutes in studyBlocks.reversed() where remaining > 0 {
            let duration = min(remaining, minutes * 60)
            durations.append(duration)
            remaining -= duration
        }

        var start = now.addingTimeInterval(TimeInterval(breakSecondsRemaining))
        var secondsAfter = studySecondsRemaining
        blocks = durations.reversed().map { duration in
            let end = start.addingTimeInterval(TimeInterval(duration))
            secondsAfter -= duration
            let block = Block(
                start: start, end: end, studySecondsAfter: secondsAfter,
                reminderTitle: secondsAfter == 0
                    ? "Study session complete"
                    : "Time for a \(breakMinutes)-minute break"
            )
            start = end.addingTimeInterval(TimeInterval(breakMinutes * 60))
            return block
        }
    }

    func countdown(at now: Date) -> (study: Int, interval: Int, isBreak: Bool) {
        guard let block = blocks.first(where: { $0.end > now }) else { return (0, 0, false) }
        let isBreak = now < block.start
        let interval = (isBreak ? block.start : block.end).timeIntervalSince(now)
        let study = block.end.timeIntervalSince(max(now, block.start))
        return (block.studySecondsAfter + Int(ceil(study)), Int(ceil(interval)), isBreak)
    }
}
#endif
