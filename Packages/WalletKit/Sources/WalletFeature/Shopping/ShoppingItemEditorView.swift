import SwiftUI
import WalletDomain

/// Route item so creating (`item == nil`) and editing share one `sheet(item:)` binding.
struct ShoppingItemEditorRoute: Identifiable {
    let id = UUID()
    var item: ShoppingItem?
    var store: ShoppingStore
}

/// Add or edit a shopping item: the store's tile and a large name field at the top, Details rows
/// for the store and quantity, and row-styled Actions when editing — laid out like the other editors.
struct ShoppingItemEditorView: View {
    @ObservedObject var viewModel: ShoppingListViewModel
    let item: ShoppingItem?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var quantity: String
    @State private var store: ShoppingStore
    @State private var isBusy = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?

    private enum Field { case name, quantity }

    init(viewModel: ShoppingListViewModel, item: ShoppingItem? = nil, store: ShoppingStore = .grocery) {
        self.viewModel = viewModel
        self.item = item
        _name = State(initialValue: item?.name ?? "")
        _quantity = State(initialValue: item?.quantity ?? "")
        _store = State(initialValue: item?.store ?? store)
    }

    private var liveItem: ShoppingItem? {
        item.map { target in viewModel.items.first(where: { $0.id == target.id }) ?? target }
    }

    private var normalizedName: String { ShoppingItem.normalized(name) }

    /// An item still to buy with the same name; adding a name that matches a bought item puts that
    /// one back instead, so only these block saving.
    private var pendingDuplicate: ShoppingItem? {
        guard !normalizedName.isEmpty, liveItem?.isPurchased != true else { return nil }
        let key = ShoppingItem.nameKey(normalizedName)
        return viewModel.items.first { existing in
            existing.id != item?.id && !existing.isPurchased && ShoppingItem.nameKey(existing.name) == key
        }
    }

    private var validationHint: String? {
        if normalizedName.count > ShoppingItem.maximumNameLength {
            return "Keep the name under \(ShoppingItem.maximumNameLength) characters."
        }
        if ShoppingItem.normalized(quantity).count > ShoppingItem.maximumQuantityLength {
            return "Keep the quantity under \(ShoppingItem.maximumQuantityLength) characters."
        }
        if let pendingDuplicate { return "“\(pendingDuplicate.name)” is already on your list." }
        return nil
    }

    private var canSave: Bool { !isBusy && !normalizedName.isEmpty && validationHint == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    titleHeader
                    detailsSection
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .accessibilityLabel("Error: \(errorMessage)")
                    }
                    if let liveItem { actionsSection(for: liveItem) }
                }
                .background {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { focusedField = nil }
                }
                .walletEditorRows()
            }
            .scrollDismissesKeyboard(.interactively)
            .walletEditorPage()
            .disabled(isBusy)
            .navigationTitle(item == nil ? "New Item" : "Edit Item")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if isBusy { ProgressView() } else { Text(item == nil ? "Add" : "Save") }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isBusy)
            .onChange(of: name) { _, updated in
                guard updated.contains("\n") else { return }
                name = updated.replacingOccurrences(of: "\n", with: " ")
                focusedField = .quantity
            }
            .task {
                guard item == nil else { return }
                await Task.yield()
                focusedField = .name
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    private var titleHeader: some View {
        VStack(spacing: WalletMetrics.medium) {
            WalletIconTile(symbol: store.symbol, color: store.tint, large: true)
                .animation(.snappy(duration: 0.2), value: store)

            ZStack {
                if name.isEmpty && focusedField != .name {
                    Text("Item name")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextField("", text: $name, axis: .vertical)
                    .lineLimit(1...3)
                    .font(.title.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .name)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Item name")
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

    @ViewBuilder private var detailsSection: some View {
        WalletEditorSectionHeader(title: "Details") { focusedField = nil }

        RecordFormRow(symbol: store.symbol, color: store.tint, filledIcon: true) {
            WalletMenuPicker("Store", selection: $store.animation(.snappy), value: store.title) {
                ForEach(ShoppingStore.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
        }

        RecordFormRow(symbol: "number", color: .orange, filledIcon: true, showsDivider: false) {
            TextField("Quantity", text: $quantity, prompt: Text("Quantity, such as 2 or 1 kg"))
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .focused($focusedField, equals: .quantity)
                .onSubmit { Task { await save() } }
        }

        WalletEditorCaption(item == nil
            ? "Adding the name of something already in your cart puts it back on the list."
            : "Bought items stay under In Cart until you clear them, so they can be put back.")
    }

    @ViewBuilder private func actionsSection(for liveItem: ShoppingItem) -> some View {
        WalletEditorSectionHeader(title: "Actions") { focusedField = nil }

        Button { Task { await setPurchased(!liveItem.isPurchased) } } label: {
            RecordFormRow(symbol: liveItem.isPurchased ? "arrow.uturn.backward.circle" : "checkmark.circle",
                          color: liveItem.isPurchased ? .orange : ShoppingListView.tint) {
                Text(liveItem.isPurchased ? "Put Back on List" : "Mark as Bought")
                    .foregroundStyle(liveItem.isPurchased ? .orange : ShoppingListView.tint)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        WalletEditorDeleteButton(title: "Delete Item") {
            focusedField = nil
            Task { await delete() }
        }
    }

    private func save() async {
        guard canSave else { return }
        await run {
            if let item {
                try await viewModel.update(id: item.id, name: name, quantity: quantity, store: store)
            } else {
                try await viewModel.add(name: name, quantity: quantity, store: store)
            }
        }
    }

    private func setPurchased(_ purchased: Bool) async {
        guard let item else { return }
        await run { try await viewModel.setPurchased(id: item.id, purchased) }
    }

    private func delete() async {
        guard let item else { return }
        await run { try await viewModel.delete(id: item.id) }
    }

    /// Runs one change, then closes the sheet; on failure keeps it open with the error shown.
    private func run(_ change: () async throws -> Void) async {
        focusedField = nil
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            try await change()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
