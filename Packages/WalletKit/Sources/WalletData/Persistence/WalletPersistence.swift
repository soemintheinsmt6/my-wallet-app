import SwiftData

public enum WalletStorageConfiguration: Sendable {
    case cloud(containerIdentifier: String)
    case local
    case inMemory
}

public enum WalletPersistence {
    public static func makeContainer(configuration: WalletStorageConfiguration) throws -> ModelContainer {
        let schema = Schema([Item.self, AccountRecord.self, CategoryRecord.self, TagRecord.self, TransactionRecord.self, BudgetRecord.self, RecurringSeriesRecord.self, ScheduledOccurrenceRecord.self, BillReminderRecord.self, ReceiptRecord.self, DebtRecord.self, DebtPaymentRecord.self,
                             DebtAdditionRecord.self, SavingsGoalRecord.self, GoalContributionRecord.self, RecordSplitRecord.self,
                             DrinkingDayRecord.self, WorkoutDayRecord.self, WorkoutExerciseRecord.self,
                             LearningDayRecord.self, LearningCourseRecord.self, ShoppingItemRecord.self])
        let modelConfiguration: ModelConfiguration
        switch configuration {
        case .cloud(let identifier):
            modelConfiguration = ModelConfiguration(schema: schema, cloudKitDatabase: .private(identifier))
        case .local:
            modelConfiguration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        case .inMemory:
            modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: [modelConfiguration])
    }
}
