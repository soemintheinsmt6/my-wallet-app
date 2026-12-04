import SwiftUI
import WalletDomain

/// Route item so presenting a sheet for either creating (`course == nil`) or editing (`course != nil`)
/// uses a single `sheet(item:)` binding.
struct LearningCourseEditorRoute: Identifiable {
    let id = UUID()
    var course: LearningCourse?
}

/// Polished create/edit sheet for a learning course in the app's signature editor layout:
/// a large icon tile and centered title input on top, a status section with optional completion
/// date, study stats and quick Finish/Reopen action when editing, and a pinned bottom capsule button.
struct LearningCourseEditorView: View {
    private enum StatusChoice: String, CaseIterable {
        case ongoing = "Ongoing"
        case finished = "Finished"
    }

    @ObservedObject var viewModel: LearningDaysViewModel
    let course: LearningCourse?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var status: StatusChoice
    @State private var completedDate: Date
    @State private var isBusy = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(viewModel: LearningDaysViewModel, course: LearningCourse? = nil) {
        self.viewModel = viewModel
        self.course = course
        let initialCompleted = course?.completedDay?.date(in: viewModel.calendar)
            ?? viewModel.today.date(in: viewModel.calendar)
        _name = State(initialValue: course?.name ?? "")
        _status = State(initialValue: course?.isFinished == true ? .finished : .ongoing)
        _completedDate = State(initialValue: initialCompleted)
    }

    private var liveCourse: LearningCourse? {
        course.map { target in viewModel.courses.first(where: { $0.id == target.id }) ?? target }
    }

    private var progress: LearningCourseProgress? {
        course.flatMap { viewModel.courseProgress[$0.id] }
    }

    private var normalizedName: String { LearningCourse.normalizedName(name) }

    private var duplicateCourse: LearningCourse? {
        guard !normalizedName.isEmpty else { return nil }
        let key = LearningCourse.nameKey(normalizedName)
        return viewModel.courses.first { existing in
            existing.id != course?.id && LearningCourse.nameKey(existing.name) == key
        }
    }

    private var validationHint: String? {
        if normalizedName.count > LearningCourse.maximumNameLength {
            return "Keep the name under \(LearningCourse.maximumNameLength) characters."
        }
        if let duplicateCourse {
            let bucket = duplicateCourse.isFinished ? "finished" : "ongoing"
            return "“\(duplicateCourse.name)” is already in your \(bucket) courses."
        }
        return nil
    }

    private var canSave: Bool {
        !isBusy
            && !normalizedName.isEmpty
            && normalizedName.count <= LearningCourse.maximumNameLength
            && duplicateCourse == nil
    }

    private var isFinishedChoice: Bool { status == .finished }
    private var accentTint: Color { isFinishedChoice ? .green : LearningDaysView.tint }
    private var todayDate: Date { viewModel.today.date(in: viewModel.calendar) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    heroNameSection
                    statusAndStatsSection
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .accessibilityLabel("Error: \(errorMessage)")
                    }
                    if liveCourse != nil {
                        WalletEditorDeleteButton(title: "Delete Course") {
                            isNameFocused = false
                            confirmingDelete = true
                        }
                    }
                }
                .background {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { isNameFocused = false }
                }
                .walletEditorRows()
            }
            .scrollDismissesKeyboard(.interactively)
            .walletEditorPage()
            .disabled(isBusy)
            .navigationTitle(course == nil ? "New Course" : "Edit Course")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .safeAreaInset(edge: .bottom, spacing: 0) {
                WalletEditorBottomButton(
                    title: course == nil ? "Add Course" : "Save",
                    isBusy: isBusy,
                    isEnabled: canSave
                ) {
                    Task { await save() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isBusy)
                }
            }
            .confirmationDialog("Delete Course?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete “\(liveCourse?.name ?? normalizedName)”", role: .destructive) {
                    Task { await deleteCourse() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes this course and detaches it from past learning days. "
                     + "Mark as Finished instead if you want to keep your study history.")
            }
            .interactiveDismissDisabled(isBusy)
            .task {
                guard course == nil else { return }
                await Task.yield()
                isNameFocused = true
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
    }

    private var heroNameSection: some View {
        VStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: isFinishedChoice ? "checkmark.circle.fill" : "graduationcap",
                           color: accentTint,
                           large: true)
                .animation(.snappy(duration: 0.2), value: isFinishedChoice)

            VStack(spacing: WalletMetrics.tight) {
                Text("Course name")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                TextField("e.g. Swift Concurrency", text: $name)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .focused($isNameFocused)
                    .onSubmit {
                        if canSave { Task { await save() } }
                    }
                    .accessibilityLabel("Course name")

                if let validationHint {
                    Text(validationHint)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.top, WalletMetrics.hair)
                }
            }

            if let liveCourse {
                quickStatusButton(for: liveCourse)
                    .padding(.top, WalletMetrics.hair)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
    }

    @ViewBuilder private func quickStatusButton(for liveCourse: LearningCourse) -> some View {
        if liveCourse.isFinished {
            WalletActionButton(title: "Reopen as Ongoing",
                               symbol: "arrow.uturn.backward.circle.fill",
                               tint: LearningDaysView.tint) {
                Task { await applyQuickStatus(finished: false) }
            }
        } else {
            WalletActionButton(title: "Mark as Finished",
                               symbol: "checkmark.circle.fill",
                               tint: .green) {
                Task { await applyQuickStatus(finished: true) }
            }
        }
    }

    @ViewBuilder private var statusAndStatsSection: some View {
        WalletEditorSectionHeader(title: course == nil ? "Status" : "Details") { isNameFocused = false }

        let showsDividerAfterStatus = isFinishedChoice || course != nil
        RecordFormRow(symbol: isFinishedChoice ? "checkmark.circle.fill" : "book.fill",
                      color: accentTint,
                      filledIcon: true,
                      showsDivider: showsDividerAfterStatus) {
            WalletMenuPicker("Status", selection: $status.animation(.snappy), value: status.rawValue) {
                ForEach(StatusChoice.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
        }

        if isFinishedChoice {
            RecordFormRow(symbol: "calendar.badge.checkmark", color: .green, filledIcon: true,
                          showsDivider: course != nil) {
                DatePicker("Finished on", selection: $completedDate, in: ...todayDate, displayedComponents: .date)
            }
        }

        if course != nil {
            let hasLastStudied = progress?.lastStudied != nil
            RecordFormRow(symbol: "calendar", showsDivider: hasLastStudied) {
                Text("Days studied")
                Spacer()
                Text(dayCountText(progress?.daysStudied ?? 0))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            if let lastStudied = progress?.lastStudied {
                RecordFormRow(symbol: "clock.arrow.circlepath", showsDivider: false) {
                    Text("Last studied")
                    Spacer()
                    Text(lastStudied.date(in: viewModel.calendar),
                         format: .dateTime.month(.abbreviated).day().year())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }

        WalletEditorCaption(captionText)
    }

    private var captionText: String {
        if course == nil {
            return isFinishedChoice
                ? "Saves directly to your Finished courses list with its completion date."
                : "Ongoing courses appear on Learning Days so you can mark which ones you work on each day."
        }
        return isFinishedChoice
            ? "Past learning days keep showing this course. Switch Status back to Ongoing anytime to continue."
            : "Mark as Finished once you complete this course. All past study days stay in your history."
    }

    private var chosenCompletedDay: DayKey? {
        guard isFinishedChoice else { return nil }
        let picked = DayKey(completedDate, calendar: viewModel.calendar)
        return min(picked, viewModel.today)
    }

    private func save() async {
        guard canSave else { return }
        isNameFocused = false
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            if let course {
                _ = try await viewModel.updateCourse(id: course.id, name: name, completedDay: chosenCompletedDay)
            } else {
                _ = try await viewModel.createCourse(name: name, completedDay: chosenCompletedDay)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyQuickStatus(finished: Bool) async {
        guard let course else { return }
        isNameFocused = false
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            let nameToSave = canSave ? name : (liveCourse?.name ?? course.name)
            let targetDay: DayKey? = finished ? min(DayKey(completedDate, calendar: viewModel.calendar), viewModel.today) : nil
            _ = try await viewModel.updateCourse(id: course.id, name: nameToSave, completedDay: targetDay)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteCourse() async {
        guard let course else { return }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            try await viewModel.deleteCourse(id: course.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
