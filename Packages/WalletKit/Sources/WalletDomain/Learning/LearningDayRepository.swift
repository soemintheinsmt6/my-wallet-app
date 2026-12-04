import Foundation

@MainActor
public protocol LearningDayRepository: AnyObject {
    func fetchLearningDays() async throws -> [LearningDay]
    /// Replaces whatever is stored for the same day.
    func saveLearningDay(_ day: LearningDay) async throws
    func deleteLearningDay(_ day: DayKey) async throws
    func fetchLearningCourses() async throws -> [LearningCourse]
    /// Inserts a new course or updates an existing one sharing `course.id`.
    func saveLearningCourse(_ course: LearningCourse) async throws
    /// Deletes the course and detaches its ID from any marked learning days.
    func deleteLearningCourse(id: UUID) async throws
    func changes() -> AsyncStream<Void>
}
