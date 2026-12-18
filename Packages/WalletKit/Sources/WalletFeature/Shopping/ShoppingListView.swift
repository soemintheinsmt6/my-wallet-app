import SwiftUI
import WalletDomain

/// What to buy, one section per store, with a quick-add field at the end of each. Checked-off
/// items gather under In Cart until the list is cleared, so a mistaken tap can be undone.
public struct ShoppingListView: View {
    static let tint = Color.green

    @ObservedObject private var viewModel: ShoppingListViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var editorRoute: ShoppingItemEditorRoute?
    @State private var confirmingClear = false

    public init(viewModel: ShoppingListViewModel) { self.viewModel = viewModel }

    public var body: some View {
        List {
            ForEach(ShoppingStore.allCases) { store in
                let items = viewModel.toBuy(at: store)
                Section {
                    ForEach(items) { item in
                        row(for: item)
                            .walletFirstRow(item.id == items.first?.id)
                    }
                    ShoppingQuickAddRow(store: store) { name in await quickAdd(name, at: store) }
                        .walletFirstRow(items.isEmpty)
                } header: {
                    HStack {
                        Label(store.title, systemImage: store.symbol)
                        Spacer()
                        if !items.isEmpty { Text("\(items.count)").monospacedDigit() }
                    }
                }
            }

            let purchased = viewModel.purchased
            if !purchased.isEmpty {
                Section {
                    ForEach(purchased) { item in
                        row(for: item)
                            .walletFirstRow(item.id == purchased.first?.id)
                    }
                } header: {
                    Text("In Cart")
                } footer: {
                    WalletListFooter("Tap a checked item to put it back on the list.")
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if viewModel.items.isEmpty && viewModel.isLoading {
                WalletLoadingState(message: "Loading shopping list…")
            }
        }
        .navigationTitle("Shopping List")
        .toolbar {
            if !viewModel.purchased.isEmpty {
                ToolbarItem {
                    Button { confirmingClear = true } label: {
                        Label("Clear In Cart", systemImage: "cart.badge.minus")
                    }
                }
            }
            ToolbarItem {
                Button { editorRoute = ShoppingItemEditorRoute(store: .grocery) } label: {
                    Label("Add Item", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editorRoute) { route in
            ShoppingItemEditorView(viewModel: viewModel, item: route.item, store: route.store)
        }
        .alert("Clear In Cart?", isPresented: $confirmingClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                perform { try await viewModel.clearPurchased() }
            }
        } message: {
            let count = viewModel.purchased.count
            Text("Removes \(count == 1 ? "1 checked item" : "\(count) checked items") from the list. "
                 + "Items still to buy stay.")
        }
        .alert("Unable to Update Shopping List", isPresented: Binding(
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

    private func row(for item: ShoppingItem) -> some View {
        ShoppingItemRow(item: item,
                        toggle: { setPurchased(item, !item.isPurchased) },
                        edit: { editorRoute = ShoppingItemEditorRoute(item: item, store: item.store) })
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { setPurchased(item, !item.isPurchased) } label: {
                    if item.isPurchased {
                        Label("To Buy", systemImage: "arrow.uturn.backward.circle")
                    } else {
                        Label("Bought", systemImage: "checkmark.circle.fill")
                    }
                }
                .tint(item.isPurchased ? .orange : Self.tint)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button("Delete", role: .destructive) {
                    perform { try await viewModel.delete(id: item.id) }
                }
            }
            .contextMenu {
                Button(item.isPurchased ? "Put Back on List" : "Mark as Bought") {
                    setPurchased(item, !item.isPurchased)
                }
                Button("Edit") { editorRoute = ShoppingItemEditorRoute(item: item, store: item.store) }
                Button("Delete", role: .destructive) {
                    perform { try await viewModel.delete(id: item.id) }
                }
            }
    }

    private func setPurchased(_ item: ShoppingItem, _ purchased: Bool) {
        perform { try await viewModel.setPurchased(id: item.id, purchased) }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() }
            catch { viewModel.errorMessage = error.localizedDescription }
        }
    }

    /// Returns whether the item was added, so the field keeps the text when it was not.
    private func quickAdd(_ name: String, at store: ShoppingStore) async -> Bool {
        do {
            try await viewModel.add(name: name, store: store)
            return true
        } catch {
            viewModel.errorMessage = error.localizedDescription
            return false
        }
    }
}

/// A checkbox to tick the item off, and the rest of the row to open it.
private struct ShoppingItemRow: View {
    let item: ShoppingItem
    let toggle: () -> Void
    let edit: () -> Void

    private var subtitle: String? {
        var parts: [String] = []
        if !item.quantity.isEmpty { parts.append(item.quantity) }
        if item.isPurchased { parts.append(item.store.title) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: WalletMetrics.medium) {
            Button(action: toggle) {
                Image(systemName: item.isPurchased ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isPurchased ? ShoppingListView.tint : .secondary)
                    .frame(width: WalletMetrics.Tile.size, height: WalletMetrics.Tile.size)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isPurchased ? "Bought" : "Not bought")
            .accessibilityValue(item.name)
            .accessibilityHint(item.isPurchased ? "Puts the item back on the list" : "Checks the item off")

            Button(action: edit) {
                HStack(spacing: WalletMetrics.small) {
                    VStack(alignment: .leading, spacing: WalletMetrics.hair) {
                        Text(item.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(item.isPurchased ? .secondary : .primary)
                            .strikethrough(item.isPurchased)
                            .lineLimit(2)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: WalletMetrics.small)
                    WalletDisclosure()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit item")
        }
        .frame(minHeight: WalletMetrics.touchTarget)
        .walletListRowPadding(WalletMetrics.hair)
        .animation(.snappy(duration: 0.2), value: item.isPurchased)
    }
}

/// Type a name and press Return to add it to this store; the field stays focused for the next.
private struct ShoppingQuickAddRow: View {
    let store: ShoppingStore
    let add: (String) async -> Bool
    @State private var text = ""
    @State private var isAdding = false
    @FocusState private var isFocused: Bool

    private var canAdd: Bool { !isAdding && !ShoppingItem.normalized(text).isEmpty }

    var body: some View {
        HStack(spacing: WalletMetrics.medium) {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(store.tint)
                .frame(width: WalletMetrics.Tile.size, height: WalletMetrics.Tile.size)
                .accessibilityHidden(true)
            TextField("Add to \(store.title)", text: $text)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .focused($isFocused)
                .onSubmit(submit)
                .accessibilityLabel("New \(store.title.lowercased()) item")
            if canAdd {
                Button("Add", action: submit)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(store.tint)
                    .buttonStyle(.plain)
            }
        }
        .frame(minHeight: WalletMetrics.touchTarget)
        .walletListRowPadding(WalletMetrics.hair)
    }

    private func submit() {
        guard canAdd else { return }
        isAdding = true
        Task {
            if await add(text) {
                text = ""
                isFocused = true
            }
            isAdding = false
        }
    }
}
