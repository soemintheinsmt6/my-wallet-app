import Combine
import CoreData
import Foundation
import SwiftData
import WalletDomain

@MainActor
public final class SwiftDataWalletRepository: WalletRepository, AccountRepository, CategoryRepository, TagRepository, RecordRepository, WalletResetRepository, BudgetRepository, RecurringRepository, BillReminderRepository, ReceiptRepository, DebtRepository, GoalRepository, SplitRepository, DrinkingDayRepository, WorkoutDayRepository, LearningDayRepository, ShoppingListRepository {
    private let store: WalletStore
    private var subscriptions = Set<AnyCancellable>()
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var recordObservers: [UUID: AsyncStream<RecordChange>.Continuation] = [:]

    private let history = StoreHistoryFilter()

    private init(store: WalletStore) {
        self.store = store
        // Posted after iCloud imports, and also after every one of the app's own saves. Those
        // already announce themselves, so only changes the app did not make are passed on.
        NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
            .sink { @Sendable [weak self] notification in
                let coordinator = (notification.object as? NSPersistentStoreCoordinator).map(UncheckedCoordinator.init)
                Task { @MainActor [weak self] in await self?.handleStoreChange(coordinator) }
            }
            .store(in: &subscriptions)
    }

    /// A notice without a coordinator cannot be checked, so it reloads.
    private func handleStoreChange(_ coordinator: UncheckedCoordinator?) async {
        guard let coordinator else { notifyChanges(); return }
        if await history.hasForeignChanges(in: coordinator) { notifyChanges() }
    }

    public static func make(configuration: WalletStorageConfiguration) async throws -> SwiftDataWalletRepository {
        let store = try await Task.detached {
            let container = try WalletPersistence.makeContainer(configuration: configuration)
            return WalletStore(modelContainer: container)
        }.value
        return SwiftDataWalletRepository(store: store)
    }

    public func fetchEntries() async throws -> [WalletEntry] { try await store.fetchEntries() }

    public func resetWalletData() async throws {
        try await store.resetWalletData()
        notifyChanges()
    }

    public func fetchBudgets() async throws -> [Budget] { try await store.fetchBudgets() }
    public func fetchRecurringSeries() async throws -> [RecurringSeries] { try await store.fetchRecurringSeries() }
    public func fetchOccurrences() async throws -> [ScheduledOccurrence] { try await store.fetchOccurrences() }
    public func fetchBillReminders() async throws -> [BillReminder] { try await store.fetchBillReminders() }

    public func saveBudget(_ budget: Budget) async throws {
        try await store.saveBudget(budget)
        notifyChanges()
    }

    public func deleteBudget(id: UUID) async throws {
        try await store.deleteBudget(id: id)
        notifyChanges()
    }

    public func updateRecurringSeries(_ series: RecurringSeries) async throws {
        try await store.updateRecurringSeries(series)
        notifyChanges()
    }

    public func saveOccurrence(_ occurrence: ScheduledOccurrence) async throws {
        try await store.saveOccurrence(occurrence)
        notifyChanges()
    }

    public func saveBillReminder(_ bill: BillReminder) async throws {
        try await store.saveBillReminder(bill)
        notifyChanges()
    }

    public func deleteBillReminder(id: UUID) async throws {
        try await store.deleteBillReminder(id: id)
        notifyChanges()
    }

    public func markBillPaid(id: UUID, occurrenceIndex: Int, createRecord: Bool, paidAt: Date) async throws {
        try await store.markBillPaid(id: id, occurrenceIndex: occurrenceIndex, createRecord: createRecord, paidAt: paidAt)
        notifyChanges()
    }

    public func generateDueRecords(through date: Date) async throws -> Int {
        let count = try await store.generateDueRecords(through: date)
        if count > 0 { notifyChanges() }
        return count
    }

    public func fetchAccounts() async throws -> [Account] { try await store.fetchAccounts() }

    public func fetchAccountsWithLedgerVersion() async throws -> (accounts: [Account], ledgerVersion: Int?) {
        let result = try await store.fetchAccountsWithLedgerVersion()
        return (result.accounts, result.ledgerVersion)
    }

    public func fetchRecords() async throws -> [WalletRecord] { try await store.fetchRecords() }

    public func recordPhoto(id: UUID) async throws -> Data? { try await store.recordPhoto(id: id) }

    @discardableResult
    public func createRecord(id: UUID, draft: RecordDraft) async throws -> WalletRecord {
        let result = try await store.createRecord(id: id, draft: draft)
        notifyChanges(.saved(result.saved, previous: result.previous, version: result.version))
        return result.saved
    }

    @discardableResult
    public func updateRecord(id: UUID, draft: RecordDraft) async throws -> WalletRecord {
        let result = try await store.updateRecord(id: id, draft: draft)
        notifyChanges(.saved(result.saved, previous: result.previous, version: result.version))
        return result.saved
    }

    public func fetchSplits() async throws -> [RecordSplit] { try await store.fetchSplits() }

    public func saveSplit(_ split: RecordSplit) async throws {
        try await store.saveSplit(split)
        notifyChanges()
    }

    public func deleteSplit(recordID: UUID) async throws {
        try await store.deleteSplit(recordID: recordID)
        notifyChanges()
    }

    public func fetchDebts() async throws -> [Debt] { try await store.fetchDebts() }
    public func fetchDebtPayments() async throws -> [DebtPayment] { try await store.fetchDebtPayments() }

    public func debtPhoto(id: UUID) async throws -> Data? { try await store.debtPhoto(id: id) }

    public func saveDebt(_ debt: Debt, photo: DebtPhotoChange) async throws {
        try await store.saveDebt(debt, photo: photo)
        notifyChanges()
    }

    public func deleteDebt(id: UUID) async throws {
        try await store.deleteDebt(id: id)
        notifyChanges()
    }

    public func fetchDebtAdditions() async throws -> [DebtAddition] { try await store.fetchDebtAdditions() }

    public func saveDebtAddition(_ addition: DebtAddition) async throws {
        try await store.saveDebtAddition(addition)
        notifyChanges()
    }

    public func deleteDebtAddition(id: UUID) async throws {
        try await store.deleteDebtAddition(id: id)
        notifyChanges()
    }

    public func saveDebtPayment(_ payment: DebtPayment) async throws {
        try await store.saveDebtPayment(payment)
        notifyChanges()
    }

    public func deleteDebtPayment(id: UUID) async throws {
        try await store.deleteDebtPayment(id: id)
        notifyChanges()
    }

    public func fetchGoals() async throws -> [SavingsGoal] { try await store.fetchGoals() }
    public func fetchGoalContributions() async throws -> [GoalContribution] {
        try await store.fetchGoalContributions()
    }

    public func saveGoal(_ goal: SavingsGoal) async throws {
        try await store.saveGoal(goal)
        notifyChanges()
    }

    public func deleteGoal(id: UUID) async throws {
        try await store.deleteGoal(id: id)
        notifyChanges()
    }

    public func saveGoalContribution(_ contribution: GoalContribution) async throws {
        try await store.saveGoalContribution(contribution)
        notifyChanges()
    }

    public func deleteGoalContribution(id: UUID) async throws {
        try await store.deleteGoalContribution(id: id)
        notifyChanges()
    }

    public func fetchReceipts(recordID: UUID) async throws -> [Receipt] {
        try await store.fetchReceipts(recordID: recordID)
    }

    public func receiptPageCounts() async throws -> [UUID: Int] { try await store.receiptPageCounts() }

    public func saveReceipts(_ receipts: [Receipt]) async throws {
        try await store.saveReceipts(receipts)
        notifyChanges()
    }

    public func deleteReceipt(id: UUID) async throws {
        try await store.deleteReceipt(id: id)
        notifyChanges()
    }

    public func deleteReceipts(recordID: UUID) async throws {
        try await store.deleteReceipts(recordID: recordID)
        notifyChanges()
    }

    public func deleteRecord(id: UUID) async throws {
        let result = try await store.deleteRecord(id: id)
        notifyChanges(.deleted(id, previous: result.previous, version: result.version))
    }

    public func fetchTags() async throws -> [WalletTag] { try await store.fetchTags() }

    public func createTag(name: String, color: TagColor) async throws {
        try await store.createTag(name: name, color: color)
        notifyChanges()
    }

    public func updateTag(id: UUID, name: String, color: TagColor) async throws {
        try await store.updateTag(id: id, name: name, color: color)
        notifyChanges()
    }

    public func deleteTag(id: UUID) async throws {
        try await store.deleteTag(id: id)
        notifyChanges()
    }

    public func fetchDrinkingDays() async throws -> [DrinkingDay] { try await store.fetchDrinkingDays() }

    public func saveDrinkingDay(_ day: DrinkingDay) async throws {
        try await store.saveDrinkingDay(day)
        notifyChanges()
    }

    public func deleteDrinkingDay(_ day: DayKey) async throws {
        try await store.deleteDrinkingDay(day)
        notifyChanges()
    }

    public func fetchWorkoutDays() async throws -> [WorkoutDay] { try await store.fetchWorkoutDays() }

    public func saveWorkoutDay(_ day: WorkoutDay) async throws {
        try await store.saveWorkoutDay(day)
        notifyChanges()
    }

    public func deleteWorkoutDay(_ day: DayKey) async throws {
        try await store.deleteWorkoutDay(day)
        notifyChanges()
    }

    public func fetchWorkoutExercises() async throws -> [String] { try await store.fetchWorkoutExercises() }

    public func saveWorkoutExercise(_ name: String) async throws {
        try await store.saveWorkoutExercise(name)
        notifyChanges()
    }

    public func deleteWorkoutExercise(_ name: String) async throws {
        try await store.deleteWorkoutExercise(name)
        notifyChanges()
    }

    public func fetchLearningDays() async throws -> [LearningDay] { try await store.fetchLearningDays() }

    public func saveLearningDay(_ day: LearningDay) async throws {
        try await store.saveLearningDay(day)
        notifyChanges()
    }

    public func deleteLearningDay(_ day: DayKey) async throws {
        try await store.deleteLearningDay(day)
        notifyChanges()
    }

    public func fetchLearningCourses() async throws -> [LearningCourse] { try await store.fetchLearningCourses() }

    public func saveLearningCourse(_ course: LearningCourse) async throws {
        try await store.saveLearningCourse(course)
        notifyChanges()
    }

    public func deleteLearningCourse(id: UUID) async throws {
        try await store.deleteLearningCourse(id: id)
        notifyChanges()
    }

    public func fetchShoppingItems() async throws -> [ShoppingItem] { try await store.fetchShoppingItems() }

    public func saveShoppingItem(_ item: ShoppingItem) async throws {
        try await store.saveShoppingItem(item)
        notifyChanges()
    }

    public func deleteShoppingItems(ids: Set<UUID>) async throws {
        try await store.deleteShoppingItems(ids: ids)
        notifyChanges()
    }

    public func fetchCategories() async throws -> [WalletCategory] { try await store.fetchCategories() }

    public func createCategory(name: String, nature: CategoryNature, parentID: UUID?) async throws {
        try await store.createCategory(name: name, nature: nature, parentID: parentID)
        notifyChanges()
    }

    public func updateCategory(id: UUID, name: String, nature: CategoryNature) async throws {
        try await store.updateCategory(id: id, name: name, nature: nature)
        notifyChanges()
    }

    public func setCategorySymbol(id: UUID, symbolName: String?) async throws {
        try await store.setCategorySymbol(id: id, symbolName: symbolName)
        notifyChanges()
    }

    public func updateAccount(id: UUID, name: String, type: AccountType, settings: AccountSettings) async throws {
        try await store.updateAccount(id: id, name: name, type: type, settings: settings)
        notifyChanges()
    }

    public func accountDeletionImpact(id: UUID) async throws -> AccountDeletionImpact {
        try await store.accountDeletionImpact(id: id)
    }

    public func deleteAccount(id: UUID, strategy: AccountDeletionStrategy) async throws {
        try await store.deleteAccount(id: id, strategy: strategy)
        notifyChanges()
    }

    public func deleteCategory(id: UUID, strategy: CategoryDeletionStrategy) async throws {
        try await store.deleteCategory(id: id, strategy: strategy)
        notifyChanges()
    }

    public func createAccount(_ account: Account) async throws {
        try await store.createAccount(account)
        notifyChanges()
    }

    public func add(_ entry: WalletEntry) async throws {
        try await store.add(entry)
        notifyChanges()
    }

    public func delete(ids: Set<UUID>) async throws {
        try await store.delete(ids: ids)
        notifyChanges()
    }

    public func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.observers.removeValue(forKey: id) }
        }
        return stream
    }

    /// Unbuffered and in order, unlike `changes()`: a dropped or merged record change would leave a
    /// screen's in-memory ledger wrong, while extra plain notices only cost a reload.
    public func recordChanges() -> AsyncStream<RecordChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<RecordChange>.makeStream(bufferingPolicy: .unbounded)
        recordObservers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.recordObservers.removeValue(forKey: id) }
        }
        return stream
    }

    /// Every write announces itself to both streams. Only single-record writes say exactly what
    /// changed; everything else, including iCloud imports, is `.unknown` and reloads.
    private func notifyChanges(_ change: RecordChange = .unknown) {
        for observer in observers.values { observer.yield(()) }
        for observer in recordObservers.values { observer.yield(change) }
    }

    deinit {
        for observer in observers.values { observer.finish() }
        for observer in recordObservers.values { observer.finish() }
    }
}
