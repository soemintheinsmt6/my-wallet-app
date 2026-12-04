import Foundation

/// A course the user is learning or has finished. Courses are kept by stable UUID so renaming or
/// finishing one updates every day that studied it without rewriting past days.
public struct LearningCourse: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    /// `nil` while the course is ongoing; set to the completion day once completely finished.
    public var completedDay: DayKey?
    public var createdAt: Date
    public var updatedAt: Date

    public var isFinished: Bool { completedDay != nil }

    public init(id: UUID = UUID(), name: String, completedDay: DayKey? = nil,
                createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.completedDay = completedDay
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public static let maximumNameLength = 80

    /// Trimmed, with runs of spaces and line breaks collapsed to one space.
    public static func normalizedName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Case- and diacritic-insensitive key for duplicate-name checks.
    public static func nameKey(_ name: String) -> String {
        normalizedName(name).folding(options: [.caseInsensitive, .diacriticInsensitive],
                                     locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Ongoing courses first (alphabetically), then finished courses (most recently finished first,
    /// then alphabetically), breaking ties by UUID for deterministic ordering across reloads.
    public static func sorted(_ courses: [LearningCourse]) -> [LearningCourse] {
        courses.sorted { lhs, rhs in
            switch (lhs.completedDay, rhs.completedDay) {
            case (nil, .some):
                return true
            case (.some, nil):
                return false
            case let (leftDay?, rightDay?) where leftDay != rightDay:
                return leftDay > rightDay
            default:
                let order = lhs.name.localizedStandardCompare(rhs.name)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }
}

/// How many marked learning days included a given course, and when it was last studied.
public struct LearningCourseProgress: Equatable, Sendable {
    public let course: LearningCourse
    public let daysStudied: Int
    public let lastStudied: DayKey?

    public init(course: LearningCourse, daysStudied: Int, lastStudied: DayKey?) {
        self.course = course
        self.daysStudied = daysStudied
        self.lastStudied = lastStudied
    }

    /// Tallies every course in `courses` across `days` in a single pass, preserving `courses` order.
    public static func tally(courses: [LearningCourse], days: [LearningDay]) -> [UUID: LearningCourseProgress] {
        var counts: [UUID: Int] = [:]
        var latest: [UUID: DayKey] = [:]
        for entry in days {
            for id in Set(entry.courseIDs) {
                counts[id, default: 0] += 1
                if let previous = latest[id] {
                    if entry.day > previous { latest[id] = entry.day }
                } else {
                    latest[id] = entry.day
                }
            }
        }
        return Dictionary(uniqueKeysWithValues: courses.map { course in
            (course.id, LearningCourseProgress(course: course,
                                               daysStudied: counts[course.id, default: 0],
                                               lastStudied: latest[course.id]))
        })
    }
}
