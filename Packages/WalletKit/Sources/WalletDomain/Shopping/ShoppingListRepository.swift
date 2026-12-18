import Foundation

@MainActor
public protocol ShoppingListRepository: AnyObject {
    func fetchShoppingItems() async throws -> [ShoppingItem]
    /// Inserts a new item or updates an existing one sharing `item.id`.
    func saveShoppingItem(_ item: ShoppingItem) async throws
    /// Deleting an item that is already gone is not an error.
    func deleteShoppingItems(ids: Set<UUID>) async throws
    func changes() -> AsyncStream<Void>
}
