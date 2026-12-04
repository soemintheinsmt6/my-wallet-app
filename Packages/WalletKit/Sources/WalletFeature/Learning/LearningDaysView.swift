import SwiftUI
import WalletDomain

/// Learning days as a month calendar or a year chart, alongside ongoing and finished courses.
public struct LearningDaysView: View {
    enum Scope: String, CaseIterable {
        case month = "Month"
        case year = "Year"
    }

    @ObservedObject private var viewModel: LearningDaysViewModel
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("learningDays.scope") private var scope = Scope.month
    @State private var editing: DayKey?
    @State private var editingCourse: LearningCourse?
    @State private var isAddingCourse = false
    @State private var newCourseName = ""

    public init(viewModel: LearningDaysViewModel) { self.viewModel = viewModel }

    /// Distinct from income green, drinking orange and workout pink.
    static let tint = Color.teal

    public var body: some View {
        List {
            Picker("View", selection: $scope) {
                ForEach(Scope.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowInsets(EdgeInsets(top: WalletMetrics.small, leading: WalletMetrics.large,
                                      bottom: WalletMetrics.small, trailing: WalletMetrics.large))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            switch scope {
            case .month: monthSections
            case .year: yearSections
            }
        }
        .listStyle(.plain)
        .navigationTitle("Learning Days")
        .toolbar {
            ToolbarItemGroup {
                NavigationLink {
                    LearningCoursesView(viewModel: viewModel)
                } label: {
                    Label("Courses", systemImage: "books.vertical")
                }
                Button { editing = viewModel.today } label: {
                    Label("Mark Today", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { day in
            LearningDayEditorView(viewModel: viewModel, day: day, existing: viewModel.days[day])
        }
        .sheet(item: $editingCourse) { course in
            LearningCourseDetailSheet(viewModel: viewModel, course: course)
        }
        .alert("Add Course", isPresented: $isAddingCourse) {
            TextField("Course name", text: $newCourseName)
            Button("Add") { addCourse() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Adds an ongoing course you can mark on each day you study it.")
        }
        .alert("Unable to Update Learning Days", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("Retry") { Task { await viewModel.reload() } }
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: { Text(viewModel.errorMessage ?? "") }
        .refreshable { await viewModel.reload() }
        .task { await viewModel.observe() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await viewModel.reload() } }
        }
    }

    // MARK: Month

    @ViewBuilder private var monthSections: some View {
        Section {
            DayTrackerPager(previousLabel: "Previous month", nextLabel: "Next month",
                            canShowNext: viewModel.canShowNextMonth,
                            showPrevious: { viewModel.showMonth(offset: -1) },
                            showNext: { viewModel.showMonth(offset: 1) },
                            title: {
                Button { viewModel.showCurrentMonth() } label: {
                    Text(viewModel.month.date(in: viewModel.calendar), format: .dateTime.month(.wide).year())
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                .accessibilityHint("Shows the current month")
            })
            .listRowSeparator(.hidden)
            DayMonthCalendar(month: viewModel.month, today: viewModel.today, calendar: viewModel.calendar,
                             tint: Self.tint, isDisabled: viewModel.isSaving,
                             isMarked: { viewModel.days[$0] != nil },
                             markedValue: "Learning day", unmarkedValue: "Day off",
                             select: { editing = $0 })
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }

        Section {
            let summary = viewModel.summary
            DayStatRow(WalletStatTile(title: "Learning", value: dayCountText(summary.learningDays),
                                      symbol: "graduationcap", tint: Self.tint),
                       WalletStatTile(title: "Days off", value: dayCountText(summary.restDays),
                                      symbol: "moon", tint: .indigo))
            DayStatRow(WalletStatTile(title: "Time", value: workoutDurationText(minutes: summary.totalMinutes),
                                      symbol: "clock", tint: Self.tint),
                       WalletStatTile(title: "Current streak", value: dayCountText(summary.currentStreak),
                                      symbol: "flame", tint: .orange))
        } footer: {
            WalletListFooter("Monthly counts include only days up to today. "
                             + "The streak counts learning days in a row up to today.")
        }

        coursesSection

        let marked = markedDaysInMonth
        if !marked.isEmpty {
            Section("This Month") {
                ForEach(marked) { day in
                    Button { editing = day.day } label: {
                        LearningDayRow(day: day,
                                       courseNames: viewModel.courseNames(for: day.courseIDs),
                                       calendar: viewModel.calendar)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit learning day")
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Remove", role: .destructive) { unmark(day.day) }
                    }
                }
            }
        }
    }

    // MARK: Year

    @ViewBuilder private var yearSections: some View {
        let heatmap = viewModel.heatmap
        Section {
            DayTrackerPager(previousLabel: "Previous year", nextLabel: "Next year",
                            canShowPrevious: viewModel.canShowEarlierYear, canShowNext: viewModel.canShowLaterYear,
                            showPrevious: { viewModel.showYear(offset: -1) },
                            showNext: { viewModel.showYear(offset: 1) },
                            title: {
                Text(yearTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
            })
            .listRowSeparator(.hidden)
            DayHeatmapView(weeks: heatmap.weeks, monthLabels: heatmap.monthLabels, first: heatmap.first,
                           today: viewModel.today, calendar: viewModel.calendar, tint: Self.tint,
                           isDisabled: viewModel.isSaving,
                           accessibilityLabel: "Learning days chart",
                           accessibilityValue: "\(heatmap.learningDays) learning days, \(heatmap.restDays) days off",
                           describe: describe) { editing = $0 }
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        } footer: {
            WalletListFooter("Darker squares mean longer study sessions. Days marked without a time use the lightest shade.")
        }

        Section {
            DayStatRow(WalletStatTile(title: "Learning", value: dayCountText(heatmap.learningDays),
                                      symbol: "graduationcap", tint: Self.tint),
                       WalletStatTile(title: "Days off", value: dayCountText(heatmap.restDays),
                                      symbol: "moon", tint: .indigo))
            DayStatRow(WalletStatTile(title: "Time", value: workoutDurationText(minutes: heatmap.totalMinutes),
                                      symbol: "clock", tint: Self.tint),
                       WalletStatTile(title: "Longest streak", value: dayCountText(heatmap.longestStreak),
                                      symbol: "flame", tint: .orange))
        }

        coursesSection
    }

    // MARK: Courses Section

    @ViewBuilder private var coursesSection: some View {
        let ongoing = viewModel.ongoingCourses
        let finishedCount = viewModel.finishedCourses.count
        Section("Ongoing Courses") {
            ForEach(ongoing) { course in
                Button { editingCourse = course } label: {
                    LearningCourseRow(course: course,
                                      progress: viewModel.courseProgress[course.id],
                                      calendar: viewModel.calendar)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        finish(course.id)
                    } label: {
                        Label("Finish", systemImage: "checkmark.circle.fill")
                    }
                    .tint(.green)
                }
            }
            if ongoing.isEmpty {
                Button {
                    newCourseName = ""
                    isAddingCourse = true
                } label: {
                    HStack(spacing: WalletMetrics.medium) {
                        WalletIconTile(symbol: "plus", color: Self.tint)
                        VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                            Text("Add Ongoing Course").font(.body.weight(.medium)).foregroundStyle(Self.tint)
                            Text("Track multiple courses and mark which ones you do each day")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: WalletMetrics.small)
                    }
                    .frame(minHeight: WalletMetrics.touchTarget)
                    .walletListRowPadding(WalletMetrics.hair)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !viewModel.courses.isEmpty {
                NavigationLink {
                    LearningCoursesView(viewModel: viewModel)
                } label: {
                    HStack(spacing: WalletMetrics.medium) {
                        WalletIconTile(symbol: "books.vertical", color: Self.tint)
                        VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                            Text("All Courses").font(.body.weight(.medium))
                            Text(coursesCountSummary(ongoing: ongoing.count, finished: finishedCount))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: WalletMetrics.small)
                    }
                    .frame(minHeight: WalletMetrics.touchTarget)
                    .walletListRowPadding(WalletMetrics.hair)
                }
            }
        }
    }

    // MARK: Helpers

    private var yearTitle: String {
        switch viewModel.heatmapPeriod {
        case .pastYear: "Past Year"
        case .year(let year): String(year)
        }
    }

    private func coursesCountSummary(ongoing: Int, finished: Int) -> String {
        if finished == 0 {
            return ongoing == 1 ? "1 ongoing" : "\(ongoing) ongoing"
        }
        return "\(ongoing) ongoing · \(finished) finished"
    }

    private func describe(_ cell: LearningHeatmap.Cell) -> String {
        let date = cell.day.date(in: viewModel.calendar).formatted(.dateTime.month(.abbreviated).day().year())
        guard cell.level > 0 else { return "\(date): day off" }
        let coursePart: String? = switch cell.courseCount {
        case 0: nil
        case 1: "1 course"
        default: "\(cell.courseCount) courses"
        }
        let parts = [coursePart, cell.minutes.map { workoutDurationText(minutes: $0) }].compactMap { $0 }
        return "\(date): \(parts.isEmpty ? "learning day" : parts.joined(separator: ", "))"
    }

    private var markedDaysInMonth: [LearningDay] {
        viewModel.days.values
            .filter { $0.day.isInMonth(of: viewModel.month) }
            .sorted { $0.day > $1.day }
    }

    private func addCourse() {
        let name = newCourseName
        Task {
            do { try await viewModel.createCourse(name: name) }
            catch { viewModel.errorMessage = error.localizedDescription }
        }
    }

    private func finish(_ id: UUID) {
        Task {
            do { try await viewModel.finishCourse(id: id) }
            catch { viewModel.errorMessage = error.localizedDescription }
        }
    }

    private func unmark(_ day: DayKey) {
        Task {
            do { try await viewModel.unmark(day) }
            catch { viewModel.errorMessage = error.localizedDescription }
        }
    }
}

private struct LearningDayRow: View {
    let day: LearningDay
    let courseNames: [String]
    let calendar: Calendar

    private var coursesSubtitle: String? {
        courseNames.isEmpty ? nil : courseNames.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: "graduationcap", color: LearningDaysView.tint)
            VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                Text(day.day.date(in: calendar), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                if let coursesSubtitle {
                    Text(coursesSubtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if !day.note.isEmpty {
                    Text(day.note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: WalletMetrics.small)
            if let minutes = day.minutes {
                Text(workoutDurationText(minutes: minutes))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            WalletDisclosure()
        }
        .frame(minHeight: WalletMetrics.touchTarget)
        .walletListRowPadding(WalletMetrics.hair)
        .contentShape(Rectangle())
    }
}
