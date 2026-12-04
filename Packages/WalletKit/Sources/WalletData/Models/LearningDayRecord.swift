import Foundation
import SwiftData
import WalletDomain

/// One marked learning day. CloudKit cannot enforce uniqueness, so two devices marking the same day
/// offline can both upload a row; reads keep the newest per `dayValue` and saves fold the extras away.
/// Every property is defaulted, keeping this an additive, CloudKit-compatible model.
@Model
final class LearningDayRecord {
    var dayValue: String = ""
    var minutes: Int?
    /// Course UUID strings, one per line.
    var courseIDsValue: String = ""
    var note: String = ""
    var updatedAt: Date = Date()

    init(day: LearningDay) {
        dayValue = day.day.rawValue
        apply(day)
    }

    func apply(_ day: LearningDay) {
        minutes = day.minutes
        courseIDsValue = day.courseIDs.map(\.uuidString).joined(separator: "\n")
        note = day.note
        updatedAt = day.updatedAt
    }

    var parsedCourseIDs: [UUID] {
        LearningDay.uniqueCourseIDs(courseIDsValue.split(separator: "\n").compactMap { UUID(uuidString: String($0)) })
    }

    var learningDay: LearningDay? {
        guard let key = DayKey(rawValue: dayValue) else { return nil }
        return LearningDay(day: key, minutes: minutes, courseIDs: parsedCourseIDs, note: note, updatedAt: updatedAt)
    }
}

/// A course the user is learning or has finished. Reads keep the newest replica per `id` and saves
/// fold extra replicas away. Every property is defaulted for CloudKit compatibility.
@Model
final class LearningCourseRecord {
    var id: UUID = UUID()
    var name: String = ""
    /// A `DayKey` raw value when the course is completely finished, or `nil` while ongoing.
    var completedDayValue: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(course: LearningCourse) {
        id = course.id
        createdAt = course.createdAt
        apply(course)
    }

    func apply(_ course: LearningCourse) {
        name = course.name
        completedDayValue = course.completedDay?.rawValue
        createdAt = course.createdAt
        updatedAt = course.updatedAt
    }

    var learningCourse: LearningCourse {
        LearningCourse(id: id, name: name,
                       completedDay: completedDayValue.flatMap(DayKey.init(rawValue:)),
                       createdAt: createdAt, updatedAt: updatedAt)
    }
}
