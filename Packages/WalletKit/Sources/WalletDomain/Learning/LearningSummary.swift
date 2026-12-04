import Foundation

/// Figures for one calendar month, counting only days up to today, plus the current learning streak.
public struct LearningSummary: Equatable, Sendable {
    public let learningDays: Int
    public let restDays: Int
    /// Sum of the days that recorded study minutes; days marked without a time add nothing.
    public let totalMinutes: Int
    /// Consecutive learning days ending today, whichever month is shown. An unmarked today does not
    /// break the run, since the day is not over yet; it counts once marked.
    public let currentStreak: Int

    public init(days: [LearningDay], month: DayKey, today: DayKey, calendar: Calendar = .current) {
        let inMonth = days.filter { $0.day.isInMonth(of: month) && $0.day <= today }
        learningDays = inMonth.count
        totalMinutes = inMonth.reduce(0) { $0 + ($1.minutes ?? 0) }
        restDays = max(0, DayKey.elapsedDays(in: month, today: today, calendar: calendar) - inMonth.count)

        let marked = Set(days.map(\.day))
        var day = marked.contains(today) ? today : today.adding(days: -1, calendar: calendar)
        var streak = 0
        while marked.contains(day) {
            streak += 1
            day = day.adding(days: -1, calendar: calendar)
        }
        currentStreak = streak
    }
}
