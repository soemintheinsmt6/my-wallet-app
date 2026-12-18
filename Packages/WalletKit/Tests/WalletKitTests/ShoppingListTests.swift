import Foundation
import SwiftData
import Testing
@testable import WalletData
import WalletDomain
@testable import WalletFeature

@MainActor
struct ShoppingListTests {
    /// A clock that moves one second per reading, so ordering by time is deterministic.
    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_000)
        func tick() -> Date {
            current = current.addingTimeInterval(1)
            return current
        }
    }

    private func makeUseCases() async throws -> (ShoppingListUseCases, SwiftDataWalletRepository) {
        let repository = try await SwiftDataWalletRepository.make(configuration: .inMemory)
        let clock = Clock()
        return (ShoppingListUseCases(repository: repository, now: { clock.tick() }), repository)
    }

    @Test func addedItemsAreNormalizedKeptInOrderAndSplitByStore() async throws {
        let (useCases, _) = try await makeUseCases()
        let milk = try await useCases.add(name: "  Fresh   milk \n", quantity: " 2  bottles ", store: .supermarket)
        try await useCases.add(name: "Tomatoes", quantity: "1 kg", store: .grocery)
        try await useCases.add(name: "Bread", store: .supermarket)

        #expect(milk.name == "Fresh milk")
        #expect(milk.quantity == "2 bottles")
        #expect(!milk.isPurchased)
        let loaded = try await useCases.load()
        #expect(loaded.map(\.name) == ["Fresh milk", "Tomatoes", "Bread"])
        #expect(loaded.map(\.store) == [.supermarket, .grocery, .supermarket])
    }

    @Test func rejectsInvalidNamesLongQuantitiesAndItemsAlreadyOnTheList() async throws {
        let (useCases, _) = try await makeUseCases()
        for invalid in ["", "   ", String(repeating: "a", count: ShoppingItem.maximumNameLength + 1)] {
            await #expect(throws: ShoppingListError.invalidName) {
                try await useCases.add(name: invalid, store: .grocery)
            }
        }
        await #expect(throws: ShoppingListError.invalidQuantity) {
            try await useCases.add(name: "Rice", quantity: String(repeating: "9", count: ShoppingItem.maximumQuantityLength + 1),
                                   store: .grocery)
        }

        let eggs = try await useCases.add(name: "Eggs", store: .grocery)
        // Same item counts as a duplicate whatever the case, accents or store.
        await #expect(throws: ShoppingListError.alreadyOnList("Eggs")) {
            try await useCases.add(name: "eggs", store: .supermarket)
        }
        let rice = try await useCases.add(name: "Rice", store: .grocery)
        await #expect(throws: ShoppingListError.alreadyOnList("Eggs")) {
            try await useCases.update(id: rice.id, name: "EGGS", quantity: "", store: .grocery)
        }
        await #expect(throws: ShoppingListError.notFound) {
            try await useCases.update(id: UUID(), name: "Flour", quantity: "", store: .grocery)
        }
        // Renaming an item to its own name with different case is not a duplicate.
        let renamed = try await useCases.update(id: eggs.id, name: "eggs", quantity: "12", store: .supermarket)
        #expect(renamed.name == "eggs")
        #expect(renamed.quantity == "12")
        #expect(renamed.store == .supermarket)
        #expect(try await useCases.load().count == 2)
    }

    @Test func checkingOffMovesItemsToTheEndAndClearingRemovesOnlyBoughtItems() async throws {
        let (useCases, _) = try await makeUseCases()
        let apples = try await useCases.add(name: "Apples", store: .grocery)
        let soap = try await useCases.add(name: "Soap", store: .supermarket)
        let onions = try await useCases.add(name: "Onions", store: .grocery)

        try await useCases.setPurchased(id: apples.id, true)
        try await useCases.setPurchased(id: onions.id, true)
        var loaded = try await useCases.load()
        // Still to buy first; then bought, most recently checked off first.
        #expect(loaded.map(\.name) == ["Soap", "Onions", "Apples"])
        #expect(loaded.map(\.isPurchased) == [false, true, true])

        // Checking off twice is harmless; unchecking puts it back.
        try await useCases.setPurchased(id: onions.id, true)
        try await useCases.setPurchased(id: onions.id, false)
        loaded = try await useCases.load()
        #expect(loaded.filter { !$0.isPurchased }.map(\.name) == ["Soap", "Onions"])

        #expect(try await useCases.clearPurchased() == 1)
        #expect(try await useCases.load().map(\.id) == [soap.id, onions.id])
        #expect(try await useCases.clearPurchased() == 0)

        try await useCases.delete(id: soap.id)
        try await useCases.delete(id: soap.id)
        #expect(try await useCases.load().map(\.id) == [onions.id])
    }

    @Test func reAddingABoughtItemPutsItBackInsteadOfDuplicatingIt() async throws {
        let (useCases, _) = try await makeUseCases()
        let coffee = try await useCases.add(name: "Coffee", quantity: "1", store: .supermarket)
        try await useCases.add(name: "Butter", store: .grocery)
        try await useCases.setPurchased(id: coffee.id, true)

        let restored = try await useCases.add(name: "coffee", quantity: "2 packs", store: .grocery)
        #expect(restored.id == coffee.id)
        #expect(!restored.isPurchased)
        #expect(restored.quantity == "2 packs")
        #expect(restored.store == .grocery)
        let loaded = try await useCases.load()
        #expect(loaded.count == 2)
        // Placed after items already on the list, like a newly added one.
        #expect(loaded.map(\.name) == ["Butter", "coffee"])
    }

    @Test func uncheckingIsRefusedWhenTheSameItemWasAddedAgain() async throws {
        let (useCases, repository) = try await makeUseCases()
        let first = try await useCases.add(name: "Milk", store: .grocery)
        try await useCases.setPurchased(id: first.id, true)
        // Another device added a fresh "Milk" while this one was checked off.
        try await repository.saveShoppingItem(ShoppingItem(name: "Milk", store: .supermarket))

        await #expect(throws: ShoppingListError.alreadyOnList("Milk")) {
            try await useCases.setPurchased(id: first.id, false)
        }
        await #expect(throws: ShoppingListError.notFound) {
            try await useCases.setPurchased(id: UUID(), true)
        }
    }

    @Test func duplicateReplicasResolveToNewestAndFoldOnSave() async throws {
        let container = try WalletPersistence.makeContainer(configuration: .inMemory)
        let context = ModelContext(container)
        let id = UUID()
        context.insert(ShoppingItemRecord(item: ShoppingItem(id: id, name: "Old", updatedAt: Date(timeIntervalSince1970: 100))))
        context.insert(ShoppingItemRecord(item: ShoppingItem(id: id, name: "New", store: .supermarket,
                                                             updatedAt: Date(timeIntervalSince1970: 200))))
        try context.save()

        let store = WalletStore(modelContainer: container)
        let items = try await store.fetchShoppingItems()
        #expect(items.map(\.name) == ["New"])
        #expect(items.first?.store == .supermarket)

        try await store.saveShoppingItem(ShoppingItem(id: id, name: "Saved"))
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ShoppingItemRecord>()) == 1)
        #expect(try await store.fetchShoppingItems().map(\.name) == ["Saved"])
    }

    @Test func shoppingListStaysOutOfWalletReset() async throws {
        let (useCases, repository) = try await makeUseCases()
        let item = try await useCases.add(name: "Cheese", store: .supermarket)
        try await repository.resetWalletData()
        #expect(try await useCases.load().map(\.id) == [item.id])
    }

    @Test func viewModelGroupsItemsByStoreCountsRemainingAndReportsLoadFailures() async throws {
        let (useCases, _) = try await makeUseCases()
        let viewModel = ShoppingListViewModel(useCases: useCases)
        await viewModel.observe()
        #expect(viewModel.items.isEmpty)
        #expect(!viewModel.isLoading)

        let carrots = try await viewModel.add(name: "Carrots", store: .grocery)
        try await viewModel.add(name: "Shampoo", quantity: "1", store: .supermarket)
        try await viewModel.add(name: "Garlic", store: .grocery)
        #expect(viewModel.toBuy(at: .grocery).map(\.name) == ["Carrots", "Garlic"])
        #expect(viewModel.toBuy(at: .supermarket).map(\.name) == ["Shampoo"])
        #expect(viewModel.remainingCount == 3)

        try await viewModel.setPurchased(id: carrots.id, true)
        #expect(viewModel.toBuy(at: .grocery).map(\.name) == ["Garlic"])
        #expect(viewModel.purchased.map(\.name) == ["Carrots"])
        #expect(viewModel.remainingCount == 2)

        try await viewModel.clearPurchased()
        #expect(viewModel.purchased.isEmpty)
        #expect(viewModel.items.count == 2)

        let failing = ShoppingListViewModel(useCases: ShoppingListUseCases(repository: FailingShoppingRepository()))
        await failing.reload()
        #expect(failing.items.isEmpty)
        #expect(failing.errorMessage == FailingShoppingRepository.Failure.offline.localizedDescription)
        #expect(!failing.isLoading)
    }
}

@MainActor
private final class FailingShoppingRepository: ShoppingListRepository {
    enum Failure: LocalizedError {
        case offline
        var errorDescription: String? { "The list could not be loaded." }
    }

    func fetchShoppingItems() async throws -> [ShoppingItem] { throw Failure.offline }
    func saveShoppingItem(_ item: ShoppingItem) async throws { throw Failure.offline }
    func deleteShoppingItems(ids: Set<UUID>) async throws { throw Failure.offline }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
