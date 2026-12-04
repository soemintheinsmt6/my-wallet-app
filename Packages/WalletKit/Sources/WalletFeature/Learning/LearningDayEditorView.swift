import SwiftUI
import WalletDomain

/// Mark a day as a learning day, select which courses were done, and optionally log study time and a note.
struct LearningDayEditorView: View {
    @ObservedObject var viewModel: LearningDaysViewModel
    let day: DayKey
    let existing: LearningDay?
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Int
    @State private var courseIDs: [UUID]
    @State private var note: String
    @State private var errorMessage: String?
    @State private var choosingCourses = false
    @State private var editingNote = false
    @ScaledMetric(relativeTo: .largeTitle) private var countFontSize = 60

    private static let step = 5

    init(viewModel: LearningDaysViewModel, day: DayKey, existing: LearningDay?) {
        self.viewModel = viewModel
        self.day = day
        self.existing = existing
        _minutes = State(initialValue: existing?.minutes ?? 0)
        _courseIDs = State(initialValue: existing?.courseIDs ?? [])
        _note = State(initialValue: existing?.note ?? "")
    }

    private var date: Date { day.date(in: viewModel.calendar) }

    private var dayFormat: Date.FormatStyle {
        let short = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        return viewModel.calendar.isDate(date, equalTo: .now, toGranularity: .year) ? short : short.year()
    }

    private var selectedCourseSummary: String? {
        let names = viewModel.courseNames(for: courseIDs)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    durationSection
                    WalletEditorSectionHeader(title: "General")
                    RecordFormRow(symbol: "graduationcap") {
                        WalletEditorNavigationButton(title: "Courses", value: selectedCourseSummary) {
                            choosingCourses = true
                        }
                    }
                    RecordFormRow(symbol: "calendar") {
                        Text("Day")
                        Spacer()
                        Text(date, format: dayFormat)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    RecordFormRow(symbol: "square.and.pencil", showsDivider: false) {
                        WalletEditorNavigationButton(title: "Note", value: note.isEmpty ? nil : note) {
                            editingNote = true
                        }
                    }
                    WalletEditorCaption("Time and courses are optional. Tick the courses you worked on, "
                                        + "or leave them empty to just mark the day.")
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .accessibilityLabel("Error: \(errorMessage)")
                    }
                    if existing != nil {
                        WalletEditorDeleteButton(title: "Remove Learning Day") { Task { await unmark() } }
                    }
                }
                .walletEditorRows()
            }
            .walletEditorPage()
            .disabled(viewModel.isSaving)
            .navigationTitle(existing == nil ? "Mark Learning Day" : "Edit Learning Day")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(isPresented: $choosingCourses) {
                LearningDayCourseSelection(viewModel: viewModel, day: day, selection: $courseIDs)
            }
            .navigationDestination(isPresented: $editingNote) {
                RecordTextEntry(title: "Note", text: $note, caption: "Add note", multiline: true)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if viewModel.isSaving { ProgressView() } else { Text(existing == nil ? "Mark" : "Save") }
                    }
                    .disabled(viewModel.isSaving || note.count > LearningDay.maximumNoteLength)
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
    }

    private var durationSection: some View {
        VStack(spacing: 4) {
            Text("Time")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack(spacing: WalletMetrics.large) {
                stepButton(symbol: "minus", label: "Less time", isEnabled: minutes > 0) {
                    minutes = Self.stepDown(minutes)
                }
                Group {
                    if minutes == 0 {
                        Text("Not recorded")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: WalletMetrics.tight) {
                            Text(minutes, format: .number)
                                .font(.system(size: countFontSize))
                                .foregroundStyle(LearningDaysView.tint)
                                .contentTransition(.numericText(value: Double(minutes)))
                            Text("min")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: countFontSize * 1.2)
                stepButton(symbol: "plus", label: "More time", isEnabled: minutes < LearningDay.maximumMinutes) {
                    minutes = Self.stepUp(minutes)
                }
            }
            .animation(.snappy, value: minutes)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time")
        .accessibilityValue(minutes == 0 ? "Not recorded" : workoutDurationText(minutes: minutes))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = Self.stepUp(minutes)
            case .decrement: minutes = Self.stepDown(minutes)
            @unknown default: break
            }
        }
    }

    static func stepUp(_ minutes: Int) -> Int {
        min((minutes / step + 1) * step, LearningDay.maximumMinutes)
    }

    static func stepDown(_ minutes: Int) -> Int {
        max(((minutes - 1) / step) * step, 0)
    }

    private func stepButton(symbol: String, label: String, isEnabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 52, height: 52)
                .background(Circle().fill(LearningDaysView.tint.opacity(0.15)))
                .foregroundStyle(LearningDaysView.tint)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private func save() async {
        errorMessage = nil
        do {
            try await viewModel.mark(day, minutes: minutes == 0 ? nil : minutes, courseIDs: courseIDs, note: note)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func unmark() async {
        errorMessage = nil
        do {
            try await viewModel.unmark(day)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

/// Tick which courses were worked on for `day`, type a new ongoing course in place without leaving
/// the screen, or swipe right to mark a course completely finished on `day`.
struct LearningDayCourseSelection: View {
    @ObservedObject var viewModel: LearningDaysViewModel
    let day: DayKey
    @Binding var selection: [UUID]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    private static let leadingColumn: CGFloat = 36
    private static let pushDuration = Duration.milliseconds(400)

    private var trimmedQuery: String { LearningCourse.normalizedName(query) }
    private var isFull: Bool { selection.count >= LearningDay.maximumCoursesPerDay }

    private var existingMatch: LearningCourse? {
        guard !trimmedQuery.isEmpty else { return nil }
        let key = LearningCourse.nameKey(trimmedQuery)
        return viewModel.courses.first { LearningCourse.nameKey($0.name) == key }
    }

    var body: some View {
        List {
            fieldRow.walletFirstRow(true)
            if !trimmedQuery.isEmpty, existingMatch == nil {
                inlineAddRow
            }
            if trimmedQuery.isEmpty {
                browseRows
            } else {
                searchRows
            }
            if isFull {
                WalletListFooter("A day can list up to \(LearningDay.maximumCoursesPerDay) courses.")
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationTitle(selection.isEmpty ? "Courses" : "Courses (\(selection.count))")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            await Task.yield()
            #if os(iOS)
            try? await Task.sleep(for: Self.pushDuration)
            guard !Task.isCancelled else { return }
            #endif
            if viewModel.courses.isEmpty { fieldFocused = true }
        }
        .alert("Unable to Update Courses", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var fieldRow: some View {
        HStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: "graduationcap", color: LearningDaysView.tint)
            TextField("Search or add a course", text: $query)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .focused($fieldFocused)
                .disabled(isFull)
                .onSubmit { submitField() }
                .accessibilityLabel("Course name")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear text")
            }
        }
        .frame(minHeight: WalletMetrics.touchTarget)
    }

    private var inlineAddRow: some View {
        let name = trimmedQuery
        let tooLong = name.count > LearningCourse.maximumNameLength
        return Button { add(name) } label: {
            HStack(spacing: WalletMetrics.medium) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(LearningDaysView.tint)
                    .frame(width: Self.leadingColumn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                    Text("Add “\(name)”")
                        .font(.body.weight(.medium))
                        .foregroundStyle(LearningDaysView.tint)
                        .lineLimit(1)
                    if tooLong {
                        Text("Keep it under \(LearningCourse.maximumNameLength) characters.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else {
                        Text("Adds to Ongoing Courses and ticks it for this day")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .frame(minHeight: WalletMetrics.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFull || tooLong)
    }

    @ViewBuilder private var browseRows: some View {
        let ongoing = viewModel.ongoingCourses
        if !ongoing.isEmpty {
            sectionLabel("Ongoing")
            ForEach(ongoing) { course in
                courseTickRow(course)
            }
        }

        let finished = viewModel.finishedCourses
        if !finished.isEmpty {
            sectionLabel("Finished")
            ForEach(finished) { course in
                courseTickRow(course)
            }
        }

        if ongoing.isEmpty && finished.isEmpty {
            WalletListFooter("Type a course name above to add your first ongoing course and tick it for this day.")
                .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder private var searchRows: some View {
        let search = trimmedQuery
        let matches = viewModel.courses.filter { $0.name.localizedCaseInsensitiveContains(search) }
        if !matches.isEmpty {
            sectionLabel("Matching Courses")
            ForEach(matches) { course in
                courseTickRow(course)
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, WalletMetrics.medium)
            .listRowSeparator(.hidden)
            .accessibilityAddTraits(.isHeader)
    }

    private func courseTickRow(_ course: LearningCourse) -> some View {
        let selected = selection.contains(course.id)
        let daysStudied = viewModel.courseProgress[course.id]?.daysStudied ?? 0
        return Button { withAnimation(.snappy(duration: 0.2)) { toggle(course.id) } } label: {
            HStack(spacing: WalletMetrics.medium) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? AnyShapeStyle(LearningDaysView.tint) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Self.leadingColumn)
                VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                    Text(course.name).foregroundStyle(.primary)
                    if daysStudied > 0 {
                        Text(daysStudied == 1 ? "1 day studied" : "\(daysStudied) days studied")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if course.isFinished {
                    WalletBadge(title: "Finished", tint: .green, accessibilityPrefix: "Status")
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(course.isFinished ? "\(course.name), Finished" : course.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if course.isFinished {
                Button {
                    reopen(course.id)
                } label: {
                    Label("Reopen", systemImage: "arrow.uturn.backward.circle")
                }
                .tint(LearningDaysView.tint)
            } else {
                Button {
                    finishOnThisDay(course.id)
                } label: {
                    Label("Finish", systemImage: "checkmark.circle.fill")
                }
                .tint(.green)
            }
        }
    }

    private func submitField() {
        if trimmedQuery.isEmpty {
            dismiss()
        } else if let existingMatch {
            if !selection.contains(existingMatch.id), !isFull {
                withAnimation(.snappy(duration: 0.2)) { selection.append(existingMatch.id) }
            }
            query = ""
        } else if trimmedQuery.count <= LearningCourse.maximumNameLength {
            add(trimmedQuery)
        }
    }

    private func toggle(_ id: UUID) {
        if let index = selection.firstIndex(of: id) {
            selection.remove(at: index)
        } else if !isFull {
            selection.append(id)
        }
    }

    private func add(_ name: String) {
        guard !isFull else { return }
        Task {
            do {
                let created = try await viewModel.createCourse(name: name)
                withAnimation(.snappy(duration: 0.2)) {
                    if !selection.contains(created.id) { selection.append(created.id) }
                }
                query = ""
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func finishOnThisDay(_ id: UUID) {
        if !selection.contains(id), !isFull { selection.append(id) }
        Task {
            do { try await viewModel.finishCourse(id: id, on: day) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func reopen(_ id: UUID) {
        Task {
            do { try await viewModel.reopenCourse(id: id) }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
