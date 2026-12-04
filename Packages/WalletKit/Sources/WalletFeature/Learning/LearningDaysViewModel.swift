import Combine
import Foundation
import WalletDomain

@MainActor
public final class LearningDaysViewModel: ObservableObject {
    @Published public private(set) var days: [DayKey: LearningDay] = [:] {
        didSet {
            cachedHeatmap = nil
            cachedProgress = nil
        }
    }
    @Published public private(set) var courses: [LearningCourse] = [] {
        didSet { cachedProgress = nil }
    }
    @Published public private(set) var month: DayKey
    @Published public private(set) var isLoading = true
    @Published public private(set) var isSaving = false
    @Published public var errorMessage: String?

    private let useCases: LearningDayUseCases
    private let now: () -> Date
    let calendar: Calendar
    private var loadVersion = 0
    private var observation: Task<Void, Never>?
    private var isReloading = false
    private var needsReload = false

    public init(useCases: LearningDayUseCases, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.useCases = useCases
        self.calendar = calendar
        self.now = now
        let today = DayKey(now(), calendar: calendar)
        month = DayKey(year: today.year, month: today.month, day: 1)
    }

    public var today: DayKey { DayKey(now(), calendar: calendar) }

    public var ongoingCourses: [LearningCourse] { courses.filter { !$0.isFinished } }
    public var finishedCourses: [LearningCourse] { courses.filter(\.isFinished) }

    public var summary: LearningSummary {
        LearningSummary(days: Array(days.values), month: month, today: today, calendar: calendar)
    }

    private var cachedProgress: [UUID: LearningCourseProgress]?

    public var courseProgress: [UUID: LearningCourseProgress] {
        if let cachedProgress { return cachedProgress }
        let tallied = LearningCourseProgress.tally(courses: courses, days: Array(days.values))
        cachedProgress = tallied
        return tallied
    }

    /// Resolves `ids` to course names in `courses` display order, ignoring deleted courses.
    public func courseNames(for ids: [UUID]) -> [String] {
        let wanted = Set(ids)
        return courses.filter { wanted.contains($0.id) }.map(\.name)
    }

    public var canShowNextMonth: Bool {
        (month.year, month.month) < (today.year, today.month)
    }

    public func showMonth(offset: Int) {
        guard offset <= 0 || canShowNextMonth,
              let moved = calendar.date(byAdding: .month, value: offset, to: month.date(in: calendar)) else { return }
        month = DayKey(moved, calendar: calendar)
    }

    public func showCurrentMonth() {
        month = DayKey(year: today.year, month: today.month, day: 1)
    }

    // MARK: Year

    @Published public private(set) var heatmapPeriod: LearningHeatmap.Period = .pastYear

    private var cachedHeatmap: LearningHeatmap?

    public var heatmap: LearningHeatmap {
        let today = today
        if let cachedHeatmap, cachedHeatmap.period == heatmapPeriod, cachedHeatmap.today == today {
            return cachedHeatmap
        }
        let built = LearningHeatmap(days: Array(days.values), period: heatmapPeriod, today: today, calendar: calendar)
        cachedHeatmap = built
        return built
    }

    private var heatmapYear: Int {
        if case .year(let year) = heatmapPeriod { return year }
        return today.year
    }

    public var canShowEarlierYear: Bool {
        guard let earliest = days.keys.min() else { return false }
        return heatmapYear - 1 >= earliest.year
    }

    public var canShowLaterYear: Bool { heatmapPeriod != .pastYear }

    public func showYear(offset: Int) {
        if offset < 0, !canShowEarlierYear { return }
        if offset > 0, !canShowLaterYear { return }
        let year = heatmapYear + offset
        heatmapPeriod = year >= today.year ? .pastYear : .year(year)
    }

    // MARK: Observation & Loading

    public func observe() async {
        if observation == nil {
            let changes = useCases.changes()
            observation = Task { [weak self] in
                for await _ in changes {
                    guard let self, !Task.isCancelled else { break }
                    await reload()
                }
            }
        }
        await reload()
    }

    public func reload() async {
        guard !isReloading else { needsReload = true; return }
        isReloading = true
        defer { isReloading = false }
        repeat {
            needsReload = false
            await load()
        } while needsReload
    }

    private func load() async {
        loadVersion += 1
        let version = loadVersion
        isLoading = true
        defer { if version == loadVersion { isLoading = false } }
        do {
            let loadedDays = try await useCases.loadDays()
            let loadedCourses = try await useCases.loadCourses()
            try Task.checkCancellation()
            guard version == loadVersion else { return }
            days = Dictionary(loadedDays.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
            if courses != loadedCourses { courses = loadedCourses }
        } catch is CancellationError {
        } catch {
            if version == loadVersion { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Actions

    public func mark(_ day: DayKey, minutes: Int?, courseIDs: [UUID] = [], note: String) async throws {
        guard !isSaving else { throw LearningDayError.saveInProgress }
        isSaving = true
        defer { isSaving = false }
        let saved = try await useCases.mark(day, minutes: minutes, courseIDs: courseIDs, note: note, today: today)
        days[day] = saved
        await reload()
    }

    public func unmark(_ day: DayKey) async throws {
        guard !isSaving else { throw LearningDayError.saveInProgress }
        isSaving = true
        defer { isSaving = false }
        try await useCases.unmark(day)
        days[day] = nil
        await reload()
    }

    @discardableResult
    public func createCourse(name: String, completedDay: DayKey? = nil) async throws -> LearningCourse {
        let created = try await useCases.createCourse(name: name, completedDay: completedDay, today: today)
        courses = LearningCourse.sorted(courses.filter { $0.id != created.id } + [created])
        await reload()
        return created
    }

    @discardableResult
    public func updateCourse(id: UUID, name: String, completedDay: DayKey?) async throws -> LearningCourse {
        let updated = try await useCases.updateCourse(id: id, name: name, completedDay: completedDay, today: today)
        courses = LearningCourse.sorted(courses.filter { $0.id != id } + [updated])
        await reload()
        return updated
    }

    @discardableResult
    public func renameCourse(id: UUID, name: String) async throws -> LearningCourse {
        let updated = try await useCases.renameCourse(id: id, name: name)
        courses = LearningCourse.sorted(courses.filter { $0.id != id } + [updated])
        await reload()
        return updated
    }

    @discardableResult
    public func finishCourse(id: UUID, on completedDay: DayKey? = nil) async throws -> LearningCourse {
        let targetDay = completedDay ?? today
        let updated = try await useCases.setCourseFinished(id: id, completedDay: targetDay, today: today)
        courses = LearningCourse.sorted(courses.filter { $0.id != id } + [updated])
        await reload()
        return updated
    }

    @discardableResult
    public func reopenCourse(id: UUID) async throws -> LearningCourse {
        let updated = try await useCases.setCourseFinished(id: id, completedDay: nil, today: today)
        courses = LearningCourse.sorted(courses.filter { $0.id != id } + [updated])
        await reload()
        return updated
    }

    public func deleteCourse(id: UUID) async throws {
        try await useCases.deleteCourse(id: id)
        courses.removeAll { $0.id == id }
        for (key, var entry) in days where entry.courseIDs.contains(id) {
            entry.courseIDs.removeAll { $0 == id }
            days[key] = entry
        }
        await reload()
    }
}
