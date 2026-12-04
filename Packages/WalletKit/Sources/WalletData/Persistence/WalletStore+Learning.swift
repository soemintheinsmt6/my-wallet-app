import Foundation
import SwiftData
import WalletDomain

extension WalletStore {
    func fetchLearningDays() throws -> [LearningDay] {
        let context = ModelContext(modelContainer)
        var newest: [DayKey: LearningDay] = [:]
        for day in try context.fetch(FetchDescriptor<LearningDayRecord>()).compactMap(\.learningDay) {
            if let kept = newest[day.day], kept.updatedAt >= day.updatedAt { continue }
            newest[day.day] = day
        }
        return newest.values.sorted { $0.day > $1.day }
    }

    func saveLearningDay(_ day: LearningDay) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let value = day.day.rawValue
        let records = try context.fetch(FetchDescriptor<LearningDayRecord>(predicate: #Predicate { $0.dayValue == value }))
        if let first = records.first {
            first.apply(day)
            // Fold away copies another device uploaded for the same day.
            for extra in records.dropFirst() { context.delete(extra) }
        } else {
            context.insert(LearningDayRecord(day: day))
        }
        try context.save()
    }

    func deleteLearningDay(_ day: DayKey) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let value = day.rawValue
        for record in try context.fetch(FetchDescriptor<LearningDayRecord>(predicate: #Predicate { $0.dayValue == value })) {
            context.delete(record)
        }
        if context.hasChanges { try context.save() }
    }

    func fetchLearningCourses() throws -> [LearningCourse] {
        let context = ModelContext(modelContainer)
        var newest: [UUID: LearningCourse] = [:]
        for course in try context.fetch(FetchDescriptor<LearningCourseRecord>()).map(\.learningCourse) where !course.name.isEmpty {
            if let kept = newest[course.id], kept.updatedAt >= course.updatedAt { continue }
            newest[course.id] = course
        }
        return LearningCourse.sorted(Array(newest.values))
    }

    func saveLearningCourse(_ course: LearningCourse) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let id = course.id
        let records = try context.fetch(FetchDescriptor<LearningCourseRecord>(predicate: #Predicate { $0.id == id }))
        if let first = records.first {
            first.apply(course)
            for extra in records.dropFirst() { context.delete(extra) }
        } else {
            context.insert(LearningCourseRecord(course: course))
        }
        try context.save()
    }

    func deleteLearningCourse(id: UUID) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let records = try context.fetch(FetchDescriptor<LearningCourseRecord>(predicate: #Predicate { $0.id == id }))
        // Detach the course from marked days without unmarking the days themselves.
        for dayRecord in try context.fetch(FetchDescriptor<LearningDayRecord>()) {
            let remaining = dayRecord.parsedCourseIDs.filter { $0 != id }
            if remaining.count != dayRecord.parsedCourseIDs.count {
                dayRecord.courseIDsValue = remaining.map(\.uuidString).joined(separator: "\n")
            }
        }
        for record in records { context.delete(record) }
        if context.hasChanges { try context.save() }
    }
}
