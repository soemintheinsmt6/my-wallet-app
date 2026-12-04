import Foundation

/// A day the user spent learning one or more courses. Days without one are days off.
public struct LearningDay: Identifiable, Codable, Sendable, Equatable {
    public var day: DayKey
    /// Optional study duration in minutes; a quick "worked on this course today" needs no timer.
    public var minutes: Int?
    /// Unique IDs of the courses worked on this day.
    public var courseIDs: [UUID]
    public var note: String
    public var updatedAt: Date

    public var id: DayKey { day }

    public init(day: DayKey, minutes: Int? = nil, courseIDs: [UUID] = [],
                note: String = "", updatedAt: Date = Date()) {
        self.day = day
        self.minutes = minutes
        self.courseIDs = Self.uniqueCourseIDs(courseIDs)
        self.note = note
        self.updatedAt = updatedAt
    }

    /// Preserves the order IDs were given while removing duplicates.
    public static func uniqueCourseIDs(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }
}

public enum LearningDayError: LocalizedError, Equatable {
    case invalidCourseName
    case duplicateCourseName
    case courseNotFound
    case invalidMinutes
    case noteTooLong
    case futureDay
    case tooManyCourses
    case saveInProgress

    public var errorDescription: String? {
        switch self {
        case .invalidCourseName:
            "Enter a course name of up to \(LearningCourse.maximumNameLength) characters."
        case .duplicateCourseName:
            "A course with this name already exists."
        case .courseNotFound:
            "This course could not be found."
        case .invalidMinutes:
            "Enter between 1 and \(LearningDay.maximumMinutes) minutes, or leave it blank."
        case .noteTooLong:
            "Keep the note under \(LearningDay.maximumNoteLength) characters."
        case .futureDay:
            "You can only mark today or an earlier day."
        case .tooManyCourses:
            "Choose up to \(LearningDay.maximumCoursesPerDay) courses for a day."
        case .saveInProgress:
            "Another change is being saved. Please try again."
        }
    }
}

extension LearningDay {
    /// Ten hours, enough for a full-day workshop or study session.
    public static let maximumMinutes = 600
    public static let maximumNoteLength = 500
    public static let maximumCoursesPerDay = 40
}
