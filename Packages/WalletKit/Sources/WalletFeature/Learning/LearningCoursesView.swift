import SwiftUI
import WalletDomain

/// Manage all ongoing and completely finished learning courses.
struct LearningCoursesView: View {
    @ObservedObject var viewModel: LearningDaysViewModel
    @State private var editorRoute: LearningCourseEditorRoute?
    @State private var deletingCourse: LearningCourse?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if viewModel.courses.isEmpty {
                WalletEmptyState(title: "No Courses Yet", symbol: "graduationcap",
                                 message: "Add the courses you're taking to mark which ones you work on each day.",
                                 actionTitle: "Add Course") {
                    editorRoute = LearningCourseEditorRoute()
                }
            } else {
                coursesList
            }
        }
        .navigationTitle("Courses")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                Button {
                    editorRoute = LearningCourseEditorRoute()
                } label: {
                    Label("Add Course", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editorRoute) { route in
            LearningCourseEditorView(viewModel: viewModel, course: route.course)
        }
        .confirmationDialog("Delete Course?",
                            isPresented: Binding(get: { deletingCourse != nil },
                                                 set: { if !$0 { deletingCourse = nil } }),
                            titleVisibility: .visible) {
            if let course = deletingCourse {
                Button("Delete “\(course.name)”", role: .destructive) { delete(course.id) }
            }
            Button("Cancel", role: .cancel) { deletingCourse = nil }
        } message: {
            Text("Removes this course from your list and detaches it from past learning days. "
                 + "To keep your study history, mark the course as Finished instead.")
        }
        .alert("Unable to Update Courses", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var coursesList: some View {
        List {
            let ongoing = viewModel.ongoingCourses
            if !ongoing.isEmpty {
                Section {
                    ForEach(ongoing) { course in
                        Button { editorRoute = LearningCourseEditorRoute(course: course) } label: {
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { deletingCourse = course }
                        }
                    }
                } header: {
                    Text("Ongoing")
                } footer: {
                    WalletListFooter("Swipe right or tap a course to mark it completely finished.")
                }
            }

            let finished = viewModel.finishedCourses
            if !finished.isEmpty {
                Section("Finished") {
                    ForEach(finished) { course in
                        Button { editorRoute = LearningCourseEditorRoute(course: course) } label: {
                            LearningCourseRow(course: course,
                                              progress: viewModel.courseProgress[course.id],
                                              calendar: viewModel.calendar)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                reopen(course.id)
                            } label: {
                                Label("Reopen", systemImage: "arrow.uturn.backward.circle")
                            }
                            .tint(LearningDaysView.tint)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { deletingCourse = course }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func finish(_ id: UUID) {
        Task {
            do { try await viewModel.finishCourse(id: id) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func reopen(_ id: UUID) {
        Task {
            do { try await viewModel.reopenCourse(id: id) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func delete(_ id: UUID) {
        deletingCourse = nil
        Task {
            do { try await viewModel.deleteCourse(id: id) }
            catch { errorMessage = error.localizedDescription }
        }
    }
}

/// Shared row displaying a course's name, study history or completion date, and status badge.
struct LearningCourseRow: View {
    let course: LearningCourse
    let progress: LearningCourseProgress?
    let calendar: Calendar

    private var subtitle: String {
        let count = progress?.daysStudied ?? 0
        let countText = count == 0 ? "No days marked yet" : (count == 1 ? "1 day studied" : "\(count) days studied")
        if let completedDay = course.completedDay {
            let dateText = completedDay.date(in: calendar).formatted(.dateTime.month(.abbreviated).day().year())
            return count == 0 ? "Finished \(dateText)" : "Finished \(dateText) · \(countText)"
        }
        if let lastStudied = progress?.lastStudied {
            let lastText = lastStudied.date(in: calendar).formatted(.dateTime.month(.abbreviated).day())
            return "\(countText) · Last \(lastText)"
        }
        return countText
    }

    var body: some View {
        HStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: course.isFinished ? "checkmark.circle.fill" : "book",
                           color: course.isFinished ? .green : LearningDaysView.tint)
            VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                Text(course.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: WalletMetrics.small)
            WalletBadge(title: course.isFinished ? "Finished" : "Ongoing",
                        tint: course.isFinished ? .green : LearningDaysView.tint,
                        accessibilityPrefix: "Status")
            WalletDisclosure()
        }
        .frame(minHeight: WalletMetrics.touchTarget)
        .walletListRowPadding(WalletMetrics.hair)
        .contentShape(Rectangle())
    }
}
