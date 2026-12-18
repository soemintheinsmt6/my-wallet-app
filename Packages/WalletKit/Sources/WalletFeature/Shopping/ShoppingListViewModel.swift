import Combine
import Foundation
import WalletDomain

@MainActor
public final class ShoppingListViewModel: ObservableObject {
    @Published public private(set) var items: [ShoppingItem] = []
    @Published public private(set) var isLoading = true
    @Published public var errorMessage: String?
    private let useCases: ShoppingListUseCases
    private var loadVersion = 0
    private var observation: Task<Void, Never>?
    private var isReloading = false
    private var needsReload = false

    public init(useCases: ShoppingListUseCases) { self.useCases = useCases }

    /// Items still to buy at `store`, in the order they were added.
    public func toBuy(at store: ShoppingStore) -> [ShoppingItem] {
        items.filter { !$0.isPurchased && $0.store == store }
    }

    /// Checked-off items from every store, most recently bought first.
    public var purchased: [ShoppingItem] { items.filter(\.isPurchased) }

    public var remainingCount: Int { items.lazy.filter { !$0.isPurchased }.count }

    /// Watched once however many screens ask — the list and the More screen both do.
    public func observe() async {
        if observation == nil {
            // Subscribed before the first load so a change during it is not missed.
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

    /// Folds into the load already running rather than racing it, and runs once more afterwards if
    /// something changed while it was in flight.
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
            let loaded = try await useCases.load()
            try Task.checkCancellation()
            guard version == loadVersion else { return }
            items = loaded
        } catch is CancellationError {
        } catch {
            if version == loadVersion { errorMessage = error.localizedDescription }
        }
    }

    @discardableResult
    public func add(name: String, quantity: String = "", store: ShoppingStore) async throws -> ShoppingItem {
        let item = try await useCases.add(name: name, quantity: quantity, store: store)
        await reload()
        return item
    }

    @discardableResult
    public func update(id: UUID, name: String, quantity: String, store: ShoppingStore) async throws -> ShoppingItem {
        let item = try await useCases.update(id: id, name: name, quantity: quantity, store: store)
        await reload()
        return item
    }

    public func setPurchased(id: UUID, _ purchased: Bool) async throws {
        try await useCases.setPurchased(id: id, purchased)
        await reload()
    }

    public func delete(id: UUID) async throws {
        try await useCases.delete(id: id)
        await reload()
    }

    public func clearPurchased() async throws {
        try await useCases.clearPurchased()
        await reload()
    }
}
