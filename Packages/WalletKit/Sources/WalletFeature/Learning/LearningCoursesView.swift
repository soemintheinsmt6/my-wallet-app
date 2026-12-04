import SwiftUI
import WalletDomain

/// Manage all ongoing and completely finished learning courses.
struct LearningCoursesView: View {
    @ObservedObject var viewModel: LearningDaysViewModel
    @State private var isAdding = false
    @State private var newName = ""
    @State private var editingCourse: LearningCourse?
    @State private var deletingCourse: LearningCourse?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if viewModel.courses.isEmpty {
                WalletEmptyState(title: "No Courses Yet", symbol: "graduationcap",
                                 message: "Add the courses you're taking to mark which ones you work on each day.",
                                 actionTitle: "Add Course") {
                    newName = ""
                    isAdding = true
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
                    newName = ""
                    isAdding = true
                } label: {
                    Label("Add Course", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editingCourse) { course in
            LearningCourseDetailSheet(viewModel: viewModel, course: course)
        }
        .alert("Add Course", isPresented: $isAdding) {
            TextField("Course name", text: $newName)
            Button("Add") { addCourse() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Starts as an ongoing course.")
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
                        Button { editingCourse = course } label: {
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

    private func addCourse() {
        let name = newName
        Task {
            do { try await viewModel.createCourse(name: name) }
            catch { errorMessage = error.localizedDescription }
        }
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

/// Sheet for viewing a course's study count, marking it completely finished (or reopening it),
/// renaming it, or deleting it.
struct LearningCourseDetailSheet: View {
    @ObservedObject var viewModel: LearningDaysViewModel
    let course: LearningCourse
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var editingName = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    init(viewModel: LearningDaysViewModel, course: LearningCourse) {
        self.viewModel = viewModel
        self.course = course
        _name = State(initialValue: course.name)
    }

    private var liveCourse: LearningCourse {
        viewModel.courses.first(where: { $0.id == course.id }) ?? course
    }

    private var progress: LearningCourseProgress? {
        viewModel.courseProgress[course.id]
    }

    private var canSaveRename: Bool {
        let normalized = LearningCourse.normalizedName(name)
        return !normalized.isEmpty && normalized.count <= LearningCourse.maximumNameLength
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    headerSection
                    WalletEditorSectionHeader(title: "Details")
                    RecordFormRow(symbol: "book") {
                        WalletEditorNavigationButton(title: "Name", value: LearningCourse.normalizedName(name)) {
                            editingName = true
                        }
                    }
                    RecordFormRow(symbol: "calendar", showsDivider: liveCourse.completedDay != nil) {
                        Text("Days studied")
                        Spacer()
                        Text(dayCountText(progress?.daysStudied ?? 0))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    if let completedDay = liveCourse.completedDay {
                        RecordFormRow(symbol: "checkmark.circle", color: .green, showsDivider: false) {
                            Text("Finished on")
                            Spacer()
                            Text(completedDay.date(in: viewModel.calendar),
                                 format: .dateTime.month(.abbreviated).day().year())
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    WalletEditorCaption(liveCourse.isFinished
                        ? "Past learning days keep showing this course. Reopen it anytime if you continue studying."
                        : "Mark as Finished once you complete this course. All past study days stay in your history.")
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .accessibilityLabel("Error: \(errorMessage)")
                    }
                    WalletEditorDeleteButton(title: "Delete Course") { confirmingDelete = true }
                }
                .walletEditorRows()
            }
            .walletEditorPage()
            .navigationTitle("Course")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(isPresented: $editingName) {
                RecordTextEntry(title: "Name", text: $name, caption: "Course name")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await saveRename() } }
                        .disabled(!canSaveRename)
                }
            }
            .confirmationDialog("Delete Course?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete “\(liveCourse.name)”", role: .destructive) { Task { await deleteCourse() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes this course and detaches it from past learning days. "
                     + "Mark as Finished instead if you want to keep your study history.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private var headerSection: some View {
        VStack(spacing: WalletMetrics.medium) {
            HStack(spacing: WalletMetrics.medium) {
                WalletIconTile(symbol: liveCourse.isFinished ? "checkmark.circle.fill" : "graduationcap",
                               color: liveCourse.isFinished ? .green : LearningDaysView.tint,
                               large: true)
                VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                    Text(LearningCourse.normalizedName(name).isEmpty ? liveCourse.name : LearningCourse.normalizedName(name))
                        .font(.headline)
                    WalletBadge(title: liveCourse.isFinished ? "Finished" : "Ongoing",
                                tint: liveCourse.isFinished ? .green : LearningDaysView.tint,
                                accessibilityPrefix: "Status")
                }
                Spacer()
            }
            if liveCourse.isFinished {
                WalletActionButton(title: "Reopen as Ongoing",
                                   symbol: "arrow.uturn.backward.circle.fill",
                                   tint: LearningDaysView.tint) {
                    Task { await toggleFinished(false) }
                }
            } else {
                WalletActionButton(title: "Mark as Finished",
                                   symbol: "checkmark.circle.fill",
                                   tint: .green) {
                    Task { await toggleFinished(true) }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func toggleFinished(_ finished: Bool) async {
        errorMessage = nil
        do {
            if finished {
                if LearningCourse.normalizedName(name) != liveCourse.name, canSaveRename {
                    _ = try await viewModel.renameCourse(id: course.id, name: name)
                }
                _ = try await viewModel.finishCourse(id: course.id)
            } else {
                _ = try await viewModel.reopenCourse(id: course.id)
            }
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func saveRename() async {
        errorMessage = nil
        do {
            if LearningCourse.normalizedName(name) != liveCourse.name {
                _ = try await viewModel.renameCourse(id: course.id, name: name)
            }
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func deleteCourse() async {
        errorMessage = nil
        do {
            try await viewModel.deleteCourse(id: course.id)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
