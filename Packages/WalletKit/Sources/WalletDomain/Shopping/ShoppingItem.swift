import Foundation

/// Where an item is bought, so the list can be walked one shop at a time.
public enum ShoppingStore: String, CaseIterable, Codable, Sendable, Identifiable {
    case grocery, supermarket

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .grocery: "Grocery"
        case .supermarket: "Supermarket"
        }
    }
}

/// One thing to buy. Bought items stay on the list, checked off, until the list is cleared, so a
/// mistaken tap can be undone and a regular item can be put back without retyping it.
public struct ShoppingItem: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    /// Free text such as "2", "1 kg" or "a dozen"; empty when not given.
    public var quantity: String
    public var store: ShoppingStore
    public var isPurchased: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, quantity: String = "", store: ShoppingStore = .grocery,
                isPurchased: Bool = false, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.store = store
        self.isPurchased = isPurchased
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public static let maximumNameLength = 80
    public static let maximumQuantityLength = 30

    /// Trimmed, with runs of spaces and line breaks collapsed to one space.
    public static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Case- and diacritic-insensitive key, so "Milk" and "milk" count as the same item.
    public static func nameKey(_ name: String) -> String {
        normalized(name).folding(options: [.caseInsensitive, .diacriticInsensitive],
                                 locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Items still to buy first, in the order they were added; then bought items, most recently
    /// checked off first. Ties break by UUID so the order is stable across reloads.
    public static func sorted(_ items: [ShoppingItem]) -> [ShoppingItem] {
        items.sorted { lhs, rhs in
            if lhs.isPurchased != rhs.isPurchased { return !lhs.isPurchased }
            if lhs.isPurchased {
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            } else if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}
