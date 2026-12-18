import Foundation
import SwiftData
import WalletDomain

extension WalletStore {
    func fetchShoppingItems() throws -> [ShoppingItem] {
        let context = ModelContext(modelContainer)
        var newest: [UUID: ShoppingItem] = [:]
        for item in try context.fetch(FetchDescriptor<ShoppingItemRecord>()).map(\.shoppingItem) where !item.name.isEmpty {
            if let kept = newest[item.id], kept.updatedAt >= item.updatedAt { continue }
            newest[item.id] = item
        }
        return ShoppingItem.sorted(Array(newest.values))
    }

    func saveShoppingItem(_ item: ShoppingItem) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let id = item.id
        let records = try context.fetch(FetchDescriptor<ShoppingItemRecord>(predicate: #Predicate { $0.id == id }))
        if let first = records.first {
            first.apply(item)
            // Fold away copies another device uploaded for the same item.
            for extra in records.dropFirst() { context.delete(extra) }
        } else {
            context.insert(ShoppingItemRecord(item: item))
        }
        try context.save()
    }

    func deleteShoppingItems(ids: Set<UUID>) throws {
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        for record in try context.fetch(FetchDescriptor<ShoppingItemRecord>()) where ids.contains(record.id) {
            context.delete(record)
        }
        if context.hasChanges { try context.save() }
    }
}
