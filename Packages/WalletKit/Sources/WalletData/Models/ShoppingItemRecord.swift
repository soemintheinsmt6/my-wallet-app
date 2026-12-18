import Foundation
import SwiftData
import WalletDomain

/// One shopping list item. Reads keep the newest replica per `id` and saves fold extra replicas
/// away. Every property is defaulted for CloudKit compatibility.
@Model
final class ShoppingItemRecord {
    var id: UUID = UUID()
    var name: String = ""
    var quantity: String = ""
    var storeValue: String = ShoppingStore.grocery.rawValue
    var isPurchased: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(item: ShoppingItem) {
        id = item.id
        apply(item)
    }

    func apply(_ item: ShoppingItem) {
        name = item.name
        quantity = item.quantity
        storeValue = item.store.rawValue
        isPurchased = item.isPurchased
        createdAt = item.createdAt
        updatedAt = item.updatedAt
    }

    var shoppingItem: ShoppingItem {
        ShoppingItem(id: id, name: name, quantity: quantity,
                     store: ShoppingStore(rawValue: storeValue) ?? .grocery,
                     isPurchased: isPurchased, createdAt: createdAt, updatedAt: updatedAt)
    }
}
