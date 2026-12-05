import SwiftUI
import WalletDomain

/// Create or edit a label: a live-tinted large tag tile and centered editable title at the top,
/// the shared accent-swatch color grid, and a destructive Delete Label row when editing.
struct TagEditorView: View {
    @ObservedObject var viewModel: TagsViewModel
    let tag: WalletTag?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: TagColor
    @State private var errorMessage: String?
    @State private var confirmingDelete = false
    @FocusState private var isNameFocused: Bool

    private static let colorColumns = [GridItem(.adaptive(minimum: 60), spacing: WalletMetrics.medium)]

    init(viewModel: TagsViewModel, tag: WalletTag? = nil) {
        self.viewModel = viewModel
        self.tag = tag
        _name = State(initialValue: tag?.name ?? "")
        _color = State(initialValue: tag?.color ?? .blue)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var duplicateTag: WalletTag? {
        guard !trimmedName.isEmpty else { return nil }
        let locale = Locale(identifier: "en_US_POSIX")
        let key = trimmedName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
        return viewModel.tags.first { existing in
            existing.id != tag?.id
                && existing.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == key
        }
    }

    private var validationHint: String? {
        if trimmedName.count > 80 {
            return "Keep the label name under 80 characters."
        }
        if let duplicateTag {
            return "“\(duplicateTag.name)” already exists."
        }
        return nil
    }

    private var canSave: Bool {
        !viewModel.isSaving
            && !trimmedName.isEmpty
            && trimmedName.count <= 80
            && duplicateTag == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    titleHeader
                    colorSection
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .accessibilityLabel("Error: \(errorMessage)")
                    }
                    if tag != nil {
                        WalletEditorSectionHeader(title: "Actions") { isNameFocused = false }
                        WalletEditorDeleteButton(title: "Delete Label") {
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
            .disabled(viewModel.isSaving)
            .navigationTitle(tag == nil ? "Create Label" : "Edit Label")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if viewModel.isSaving { ProgressView() } else { Text(tag == nil ? "Create" : "Save") }
                    }
                    .disabled(!canSave)
                }
            }
            .alert("Delete Label?", isPresented: $confirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    guard let tag else { return }
                    Task { await deleteLabel(id: tag.id) }
                }
            } message: {
                Text("Deletes “\(tag?.name ?? trimmedName)” and detaches it from records using it. "
                     + "No financial records or balances are removed.")
            }
            .interactiveDismissDisabled(viewModel.isSaving)
            .onChange(of: name) { _, updated in
                guard updated.contains("\n") else { return }
                name = updated.replacingOccurrences(of: "\n", with: " ")
                isNameFocused = false
                if tag == nil, canSave {
                    Task { await save() }
                }
            }
            .task {
                guard tag == nil else { return }
                await Task.yield()
                isNameFocused = true
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
    }

    private var titleHeader: some View {
        VStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: "tag.fill", color: color.tint, large: true)
                .animation(.snappy(duration: 0.2), value: color)

            ZStack {
                if name.isEmpty && !isNameFocused {
                    Text("Label name")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextField("", text: $name, axis: .vertical)
                    .lineLimit(1...2)
                    .font(.title.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .focused($isNameFocused)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Label name")
            }

            if let validationHint {
                Text(validationHint)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, WalletMetrics.xLarge)
        .padding(.vertical, WalletMetrics.xLarge)
    }

    @ViewBuilder private var colorSection: some View {
        WalletEditorSectionHeader(title: "Color") { isNameFocused = false }

        LazyVGrid(columns: Self.colorColumns, spacing: WalletMetrics.medium) {
            ForEach(TagColor.allCases) { option in
                swatch(for: option)
            }
        }
        .padding(.horizontal, WalletMetrics.large)
        .padding(.vertical, WalletMetrics.large)

        WalletEditorCaption("Use a unique name such as Work, Trip or Tax-Deductible to group records across categories.")
    }

    private func swatch(for option: TagColor) -> some View {
        let isSelected = color == option
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                color = option
            }
        } label: {
            VStack(spacing: WalletMetrics.tight) {
                ZStack {
                    Circle()
                        .fill(option.tint.gradient)
                        .frame(width: 32, height: 32)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
                Text(option.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(minWidth: 56, minHeight: WalletMetrics.touchTarget + 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func save() async {
        guard canSave else { return }
        isNameFocused = false
        errorMessage = nil
        do {
            try await viewModel.save(id: tag?.id, name: name, color: color)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteLabel(id: UUID) async {
        errorMessage = nil
        do {
            try await viewModel.delete(id: id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
