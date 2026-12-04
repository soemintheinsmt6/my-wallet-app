import Foundation

@MainActor
public struct LearningDayUseCases {
    private let repository: any LearningDayRepository

    public init(repository: any LearningDayRepository) { self.repository = repository }

    public func loadDays() async throws -> [LearningDay] {
        try await repository.fetchLearningDays()
    }

    public func loadCourses() async throws -> [LearningCourse] {
        LearningCourse.sorted(try await repository.fetchLearningCourses())
    }

    /// Saves a learning day with its note trimmed and course IDs deduplicated.
    @discardableResult
    public func mark(_ day: DayKey, minutes: Int?, courseIDs: [UUID] = [],
                     note: String, today: DayKey = DayKey(Date())) async throws -> LearningDay {
        guard day <= today else { throw LearningDayError.futureDay }
        if let minutes {
            guard (1...LearningDay.maximumMinutes).contains(minutes) else { throw LearningDayError.invalidMinutes }
        }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= LearningDay.maximumNoteLength else { throw LearningDayError.noteTooLong }
        let uniqueIDs = LearningDay.uniqueCourseIDs(courseIDs)
        guard uniqueIDs.count <= LearningDay.maximumCoursesPerDay else { throw LearningDayError.tooManyCourses }
        try Task.checkCancellation()
        let saved = LearningDay(day: day, minutes: minutes, courseIDs: uniqueIDs, note: note)
        try await repository.saveLearningDay(saved)
        return saved
    }

    public func unmark(_ day: DayKey) async throws {
        try Task.checkCancellation()
        try await repository.deleteLearningDay(day)
    }

    @discardableResult
    public func createCourse(name: String, completedDay: DayKey? = nil,
                             today: DayKey = DayKey(Date())) async throws -> LearningCourse {
        if let completedDay {
            guard completedDay <= today else { throw LearningDayError.futureDay }
        }
        let normalized = try validatedName(name)
        let existing = try await repository.fetchLearningCourses()
        let key = LearningCourse.nameKey(normalized)
        guard !existing.contains(where: { LearningCourse.nameKey($0.name) == key }) else {
            throw LearningDayError.duplicateCourseName
        }
        try Task.checkCancellation()
        let now = Date()
        let course = LearningCourse(name: normalized, completedDay: completedDay, createdAt: now, updatedAt: now)
        try await repository.saveLearningCourse(course)
        return course
    }

    @discardableResult
    public func updateCourse(id: UUID, name: String, completedDay: DayKey?,
                             today: DayKey = DayKey(Date())) async throws -> LearningCourse {
        if let completedDay {
            guard completedDay <= today else { throw LearningDayError.futureDay }
        }
        let normalized = try validatedName(name)
        let existing = try await repository.fetchLearningCourses()
        guard var course = existing.first(where: { $0.id == id }) else {
            throw LearningDayError.courseNotFound
        }
        let key = LearningCourse.nameKey(normalized)
        guard !existing.contains(where: { $0.id != id && LearningCourse.nameKey($0.name) == key }) else {
            throw LearningDayError.duplicateCourseName
        }
        try Task.checkCancellation()
        course.name = normalized
        course.completedDay = completedDay
        course.updatedAt = Date()
        try await repository.saveLearningCourse(course)
        return course
    }

    @discardableResult
    public func renameCourse(id: UUID, name: String) async throws -> LearningCourse {
        let normalized = try validatedName(name)
        let existing = try await repository.fetchLearningCourses()
        guard var course = existing.first(where: { $0.id == id }) else {
            throw LearningDayError.courseNotFound
        }
        let key = LearningCourse.nameKey(normalized)
        guard !existing.contains(where: { $0.id != id && LearningCourse.nameKey($0.name) == key }) else {
            throw LearningDayError.duplicateCourseName
        }
        try Task.checkCancellation()
        course.name = normalized
        course.updatedAt = Date()
        try await repository.saveLearningCourse(course)
        return course
    }

    /// Marks a course completely finished on `completedDay`, or reopens it as ongoing when `nil`.
    @discardableResult
    public func setCourseFinished(id: UUID, completedDay: DayKey?,
                                  today: DayKey = DayKey(Date())) async throws -> LearningCourse {
        if let completedDay {
            guard completedDay <= today else { throw LearningDayError.futureDay }
        }
        let existing = try await repository.fetchLearningCourses()
        guard var course = existing.first(where: { $0.id == id }) else {
            throw LearningDayError.courseNotFound
        }
        try Task.checkCancellation()
        course.completedDay = completedDay
        course.updatedAt = Date()
        try await repository.saveLearningCourse(course)
        return course
    }

    public func deleteCourse(id: UUID) async throws {
        try Task.checkCancellation()
        try await repository.deleteLearningCourse(id: id)
    }

    public func changes() -> AsyncStream<Void> { repository.changes() }

    private func validatedName(_ raw: String) throws -> String {
        let normalized = LearningCourse.normalizedName(raw)
        guard !normalized.isEmpty, normalized.count <= LearningCourse.maximumNameLength else {
            throw LearningDayError.invalidCourseName
        }
        return normalized
    }
}
