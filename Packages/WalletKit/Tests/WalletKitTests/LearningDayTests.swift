import Foundation
import SwiftData
import Testing
@testable import WalletData
import WalletDomain
@testable import WalletFeature

@MainActor
struct LearningDayTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private let today = DayKey(year: 2026, month: 12, day: 4)

    private func day(_ value: Int, month: Int = 12) -> DayKey {
        DayKey(year: 2026, month: month, day: value)
    }

    @Test func coursesStartOngoingCanBeFinishedReopenedRenamedAndDeleted() async throws {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let useCases = LearningDayUseCases(repository: repository)

        let swiftCourse = try await useCases.createCourse(name: "  Swift   Concurrency \n")
        let designCourse = try await useCases.createCourse(name: "System Design")
        #expect(swiftCourse.name == "Swift Concurrency")
        #expect(!swiftCourse.isFinished)
        #expect(try await useCases.loadCourses().map(\.name) == ["Swift Concurrency", "System Design"])

        await #expect(throws: LearningDayError.duplicateCourseName) {
            try await useCases.createCourse(name: "swift concurrency")
        }
        for invalid in ["", "   ", String(repeating: "a", count: LearningCourse.maximumNameLength + 1)] {
            await #expect(throws: LearningDayError.invalidCourseName) {
                try await useCases.createCourse(name: invalid)
            }
        }

        // Mark two days studying both courses, then finish Swift Concurrency.
        try await useCases.mark(day(2), minutes: 45, courseIDs: [swiftCourse.id, designCourse.id],
                                note: "actors", today: today)
        try await useCases.mark(today, minutes: 30, courseIDs: [swiftCourse.id],
                                note: "final project", today: today)

        let finished = try await useCases.setCourseFinished(id: swiftCourse.id, completedDay: today, today: today)
        #expect(finished.isFinished)
        #expect(finished.completedDay == today)

        // Ongoing comes before Finished, and past days retain the finished course's ID.
        let ordered = try await useCases.loadCourses()
        #expect(ordered.map(\.name) == ["System Design", "Swift Concurrency"])
        #expect(ordered.map(\.isFinished) == [false, true])
        #expect(try await useCases.loadDays().first?.courseIDs == [swiftCourse.id])

        // Rename updates the course while keeping its finished state.
        let renamed = try await useCases.renameCourse(id: swiftCourse.id, name: "Advanced Swift Concurrency")
        #expect(renamed.name == "Advanced Swift Concurrency")
        #expect(renamed.completedDay == today)

        // Reopen returns the course to ongoing.
        let reopened = try await useCases.setCourseFinished(id: swiftCourse.id, completedDay: nil, today: today)
        #expect(!reopened.isFinished)

        // Deleting a course detaches it from learning days without unmarking the days themselves.
        try await useCases.deleteCourse(id: swiftCourse.id)
        #expect(try await useCases.loadCourses().map(\.id) == [designCourse.id])
        let remainingDays = try await useCases.loadDays()
        #expect(remainingDays.count == 2)
        #expect(remainingDays.first { $0.day == day(2) }?.courseIDs == [designCourse.id])
        #expect(remainingDays.first { $0.day == today }?.courseIDs == [])
    }

    @Test func markingTheSameDayReplacesItDeduplicatesCoursesAndUnmarkingIsRepeatable() async throws {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let useCases = LearningDayUseCases(repository: repository)
        let course = try await useCases.createCourse(name: "Algorithms")

        let saved = try await useCases.mark(today, minutes: 60, courseIDs: [course.id, course.id],
                                            note: "  trees \n", today: today)
        #expect(saved.courseIDs == [course.id])
        #expect(saved.note == "trees")

        try await useCases.mark(today, minutes: nil, courseIDs: [], note: "", today: today)
        let days = try await useCases.loadDays()
        #expect(days.count == 1)
        #expect(days.first?.minutes == nil)
        #expect(days.first?.courseIDs == [])

        try await useCases.unmark(today)
        try await useCases.unmark(today)
        #expect(try await useCases.loadDays().isEmpty)
    }

    @Test func rejectsFutureDaysInvalidMinutesLongNotesTooManyCoursesAndMissingCourse() async throws {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let useCases = LearningDayUseCases(repository: repository)
        let tomorrow = today.adding(days: 1, calendar: calendar)

        await #expect(throws: LearningDayError.futureDay) {
            try await useCases.mark(tomorrow, minutes: 30, courseIDs: [], note: "", today: today)
        }
        for minutes in [0, -10, LearningDay.maximumMinutes + 1] {
            await #expect(throws: LearningDayError.invalidMinutes) {
                try await useCases.mark(today, minutes: minutes, courseIDs: [], note: "", today: today)
            }
        }
        await #expect(throws: LearningDayError.noteTooLong) {
            try await useCases.mark(today, minutes: 20, courseIDs: [],
                                    note: String(repeating: "x", count: LearningDay.maximumNoteLength + 1),
                                    today: today)
        }
        await #expect(throws: LearningDayError.tooManyCourses) {
            try await useCases.mark(today, minutes: nil,
                                    courseIDs: (0...LearningDay.maximumCoursesPerDay).map { _ in UUID() },
                                    note: "", today: today)
        }
        let course = try await useCases.createCourse(name: "iOS Testing")
        await #expect(throws: LearningDayError.futureDay) {
            try await useCases.setCourseFinished(id: course.id, completedDay: tomorrow, today: today)
        }
        await #expect(throws: LearningDayError.courseNotFound) {
            try await useCases.renameCourse(id: UUID(), name: "Missing")
        }
        await #expect(throws: LearningDayError.courseNotFound) {
            try await useCases.setCourseFinished(id: UUID(), completedDay: today, today: today)
        }
    }

    @Test func duplicateReplicasResolveToNewestAndFoldOnSave() async throws {
        let container = try WalletPersistence.makeContainer(configuration: .inMemory)
        let context = ModelContext(container)
        let courseID = UUID()
        context.insert(LearningCourseRecord(course: LearningCourse(id: courseID, name: "Old Title",
                                                                   updatedAt: Date(timeIntervalSince1970: 100))))
        context.insert(LearningCourseRecord(course: LearningCourse(id: courseID, name: "New Title",
                                                                   completedDay: today,
                                                                   updatedAt: Date(timeIntervalSince1970: 200))))
        context.insert(LearningDayRecord(day: LearningDay(day: today, minutes: 15,
                                                          updatedAt: Date(timeIntervalSince1970: 100))))
        context.insert(LearningDayRecord(day: LearningDay(day: today, minutes: 50, courseIDs: [courseID],
                                                          updatedAt: Date(timeIntervalSince1970: 200))))
        try context.save()

        let store = WalletStore(modelContainer: container)
        let courses = try await store.fetchLearningCourses()
        #expect(courses.count == 1)
        #expect(courses.first?.name == "New Title")
        #expect(courses.first?.completedDay == today)

        let days = try await store.fetchLearningDays()
        #expect(days.map(\.minutes) == [50])
        #expect(days.first?.courseIDs == [courseID])

        try await store.saveLearningCourse(LearningCourse(id: courseID, name: "Saved Title"))
        try await store.saveLearningDay(LearningDay(day: today, minutes: 35, courseIDs: [courseID]))
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<LearningCourseRecord>()) == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<LearningDayRecord>()) == 1)
    }

    @Test func learningCoursesAndDaysStayOutOfWalletReset() async throws {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let useCases = LearningDayUseCases(repository: repository)
        let course = try await useCases.createCourse(name: "Japanese N3")
        try await useCases.mark(today, minutes: 30, courseIDs: [course.id], note: "", today: today)
        try await repository.resetWalletData()
        #expect(try await useCases.loadCourses().map(\.id) == [course.id])
        #expect(try await useCases.loadDays().map(\.day) == [today])
    }

    @Test func summaryHeatmapAndCourseProgressCalculateDaysStreaksAndMinutes() {
        let courseA = LearningCourse(name: "Course A")
        let courseB = LearningCourse(name: "Course B", completedDay: day(3))
        let days = [
            LearningDay(day: day(1), minutes: 30, courseIDs: [courseA.id, courseB.id]),
            LearningDay(day: day(2), minutes: 45, courseIDs: [courseA.id]),
            LearningDay(day: day(3), courseIDs: [courseB.id]),
            LearningDay(day: day(29, month: 11), minutes: 60, courseIDs: [courseA.id]),
        ]

        let summary = LearningSummary(days: days, month: day(1), today: today, calendar: calendar)
        #expect(summary.learningDays == 3)
        #expect(summary.restDays == 1)
        #expect(summary.totalMinutes == 75)
        #expect(summary.currentStreak == 3)

        let progress = LearningCourseProgress.tally(courses: [courseA, courseB], days: days)
        #expect(progress[courseA.id]?.daysStudied == 3)
        #expect(progress[courseA.id]?.lastStudied == day(2))
        #expect(progress[courseB.id]?.daysStudied == 2)
        #expect(progress[courseB.id]?.lastStudied == day(3))

        #expect(LearningHeatmap.level(for: nil) == 0)
        #expect([nil, 15, 20, 21, 40, 41, 60, 61].map {
            LearningHeatmap.level(for: LearningDay(day: today, minutes: $0))
        } == [1, 1, 1, 2, 2, 3, 3, 4])

        let heatmap = LearningHeatmap(days: days, period: .pastYear, today: today, calendar: calendar)
        #expect(heatmap.learningDays == 4)
        #expect(heatmap.totalMinutes == 135)
        #expect(heatmap.longestStreak == 3)

        #expect(LearningDayEditorView.stepUp(0) == 5)
        #expect(LearningDayEditorView.stepUp(42) == 45)
        #expect(LearningDayEditorView.stepDown(42) == 40)
        #expect(LearningDayEditorView.stepDown(5) == 0)
    }

    @Test func viewModelTracksMultipleOngoingCoursesDailyProgressAndFinishing() async throws {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let now = today.date(in: calendar).addingTimeInterval(3600)
        let viewModel = LearningDaysViewModel(useCases: LearningDayUseCases(repository: repository),
                                              calendar: calendar, now: { now })
        await viewModel.observe()
        #expect(viewModel.days.isEmpty)
        #expect(viewModel.courses.isEmpty)

        let swiftUI = try await viewModel.createCourse(name: "SwiftUI Architecture")
        let english = try await viewModel.createCourse(name: "Business English")
        #expect(viewModel.ongoingCourses.count == 2)
        #expect(viewModel.finishedCourses.isEmpty)

        try await viewModel.mark(day(3), minutes: 40, courseIDs: [swiftUI.id, english.id], note: "")
        try await viewModel.mark(today, minutes: 25, courseIDs: [swiftUI.id], note: "Completed last module")
        #expect(viewModel.summary.learningDays == 2)
        #expect(viewModel.summary.currentStreak == 2)
        #expect(viewModel.courseProgress[swiftUI.id]?.daysStudied == 2)
        #expect(viewModel.courseProgress[english.id]?.daysStudied == 1)
        #expect(viewModel.courseNames(for: [english.id, swiftUI.id]) == ["Business English", "SwiftUI Architecture"])

        let finished = try await viewModel.finishCourse(id: swiftUI.id)
        #expect(finished.isFinished)
        #expect(finished.completedDay == today)
        #expect(viewModel.ongoingCourses.map(\.name) == ["Business English"])
        #expect(viewModel.finishedCourses.map(\.name) == ["SwiftUI Architecture"])
        // Past days still resolve the finished course's name.
        #expect(viewModel.courseNames(for: [english.id, swiftUI.id]) == ["Business English", "SwiftUI Architecture"])

        _ = try await viewModel.reopenCourse(id: swiftUI.id)
        #expect(viewModel.ongoingCourses.count == 2)
        #expect(viewModel.finishedCourses.isEmpty)

        // Editor supports creating an already-finished course and updating name + status atomically.
        let archived = try await viewModel.createCourse(name: "Core Data Fundamentals", completedDay: day(1))
        #expect(archived.isFinished)
        #expect(archived.completedDay == day(1))
        let updated = try await viewModel.updateCourse(id: english.id,
                                                       name: "Advanced Business English",
                                                       completedDay: day(3))
        #expect(updated.name == "Advanced Business English")
        #expect(updated.completedDay == day(3))
        await #expect(throws: LearningDayError.duplicateCourseName) {
            try await viewModel.updateCourse(id: english.id, name: "swiftui architecture", completedDay: nil)
        }
    }
}
