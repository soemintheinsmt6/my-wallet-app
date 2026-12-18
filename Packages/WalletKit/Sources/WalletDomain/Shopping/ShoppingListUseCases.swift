import Foundation

public enum ShoppingListError: LocalizedError, Equatable {
    case invalidName
    case invalidQuantity
    /// Another item with this name is still to buy; carries that item's name.
    case alreadyOnList(String)
    case notFound

    public var errorDescription: String? {
        switch self {
        case .invalidName:
            "Enter an item name with 1 to \(ShoppingItem.maximumNameLength) characters."
        case .invalidQuantity:
            "Keep the quantity under \(ShoppingItem.maximumQuantityLength) characters."
        case .alreadyOnList(let name):
            "“\(name)” is already on your list."
        case .notFound:
            "This item is no longer on your list. Close the form and refresh."
        }
    }
}

@MainActor
public struct ShoppingListUseCases {
    private let repository: any ShoppingListRepository
    private let now: () -> Date

    public init(repository: any ShoppingListRepository, now: @escaping () -> Date = Date.init) {
        self.repository = repository
        self.now = now
    }

    public func load() async throws -> [ShoppingItem] { try await repository.fetchShoppingItems() }

    /// Adds an item to buy. A bought item with the same name is put back on the list instead of
    /// being duplicated, so regular purchases can be re-added by typing their name.
    @discardableResult
    public func add(name: String, quantity: String = "", store: ShoppingStore) async throws -> ShoppingItem {
        let name = try validatedName(name)
        let quantity = try validatedQuantity(quantity)
        let items = try await repository.fetchShoppingItems()
        let key = ShoppingItem.nameKey(name)
        let matches = items.filter { ShoppingItem.nameKey($0.name) == key }
        if let pending = matches.first(where: { !$0.isPurchased }) {
            throw ShoppingListError.alreadyOnList(pending.name)
        }
        let timestamp = now()
        let item: ShoppingItem
        if var bought = matches.first {
            bought.name = name
            bought.quantity = quantity
            bought.store = store
            bought.isPurchased = false
            // Re-added items go to the end of the list, as a newly added one would.
            bought.createdAt = timestamp
            bought.updatedAt = timestamp
            item = bought
        } else {
            item = ShoppingItem(name: name, quantity: quantity, store: store,
                                createdAt: timestamp, updatedAt: timestamp)
        }
        try Task.checkCancellation()
        try await repository.saveShoppingItem(item)
        return item
    }

    @discardableResult
    public func update(id: UUID, name: String, quantity: String, store: ShoppingStore) async throws -> ShoppingItem {
        let name = try validatedName(name)
        let quantity = try validatedQuantity(quantity)
        let items = try await repository.fetchShoppingItems()
        guard var item = items.first(where: { $0.id == id }) else { throw ShoppingListError.notFound }
        if !item.isPurchased { try ensureNotPending(name, excluding: id, in: items) }
        item.name = name
        item.quantity = quantity
        item.store = store
        item.updatedAt = now()
        try Task.checkCancellation()
        try await repository.saveShoppingItem(item)
        return item
    }

    /// Checks an item off, or puts it back on the list.
    @discardableResult
    public func setPurchased(id: UUID, _ purchased: Bool) async throws -> ShoppingItem {
        let items = try await repository.fetchShoppingItems()
        guard var item = items.first(where: { $0.id == id }) else { throw ShoppingListError.notFound }
        guard item.isPurchased != purchased else { return item }
        if !purchased { try ensureNotPending(item.name, excluding: id, in: items) }
        item.isPurchased = purchased
        item.updatedAt = now()
        try Task.checkCancellation()
        try await repository.saveShoppingItem(item)
        return item
    }

    public func delete(id: UUID) async throws {
        try Task.checkCancellation()
        try await repository.deleteShoppingItems(ids: [id])
    }

    /// Removes every bought item and returns how many were removed.
    @discardableResult
    public func clearPurchased() async throws -> Int {
        let ids = Set(try await repository.fetchShoppingItems().filter(\.isPurchased).map(\.id))
        guard !ids.isEmpty else { return 0 }
        try Task.checkCancellation()
        try await repository.deleteShoppingItems(ids: ids)
        return ids.count
    }

    public func changes() -> AsyncStream<Void> { repository.changes() }

    private func validatedName(_ name: String) throws -> String {
        let name = ShoppingItem.normalized(name)
        guard !name.isEmpty, name.count <= ShoppingItem.maximumNameLength else { throw ShoppingListError.invalidName }
        return name
    }

    private func validatedQuantity(_ quantity: String) throws -> String {
        let quantity = ShoppingItem.normalized(quantity)
        guard quantity.count <= ShoppingItem.maximumQuantityLength else { throw ShoppingListError.invalidQuantity }
        return quantity
    }

    private func ensureNotPending(_ name: String, excluding id: UUID, in items: [ShoppingItem]) throws {
        let key = ShoppingItem.nameKey(name)
        if let pending = items.first(where: { $0.id != id && !$0.isPurchased && ShoppingItem.nameKey($0.name) == key }) {
            throw ShoppingListError.alreadyOnList(pending.name)
        }
    }
}
