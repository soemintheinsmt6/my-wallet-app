import CoreGraphics
import Foundation
import PDFKit
import Testing
import WalletDomain
@testable import WalletFeature

struct ReportTests {
    @Test func statementsIncludeTransferLegsAndExcludeOutOfPeriodChanges() {
        let account = Account(name: "Euro", type: .cash, currencyCode: "EUR", settings: AccountSettings(currentBalance: 90))
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var transfer = RecordDraft()
        transfer.accountID = UUID(); transfer.destinationAccountID = account.id; transfer.kind = .transfer
        transfer.amount = 20; transfer.receivedAmount = 18; transfer.date = start
        var expense = RecordDraft()
        expense.accountID = account.id; expense.amount = 8; expense.date = start.addingTimeInterval(3600)
        var future = expense
        future.amount = 20; future.date = start.addingTimeInterval(86400 * 2)
        let records = [WalletRecord(id: UUID(), draft: transfer, currencyCode: "USD", destinationCurrencyCode: "EUR"),
                       WalletRecord(id: UUID(), draft: expense, currencyCode: "EUR"), WalletRecord(id: UUID(), draft: future, currencyCode: "EUR")]
        let statement = AccountStatement.calculate(account: account, records: records, interval: DateInterval(start: start, duration: 86400))
        #expect(statement.openingBalance == 100)
        #expect(statement.entries.map(\.change) == [18, -8])
        #expect(statement.entries.map(\.balance) == [118, 110])
        #expect(statement.closingBalance == 110)
    }

    @Test func pdfPaginatesLongReportsAndPreservesText() throws {
        let colors = CategoryColor.allCases
        // Shares fall off like real spending, so the QA render shows varied bars.
        let weights = (1...70).map { 1 / Double($0) }
        let categories: [FinancialReport.Row] = (1...70).map {
            let share = weights[$0 - 1] / weights.reduce(0, +)
            return .init(title: "Category \($0): Food, household and transport", value: "$12.34", color: colors[$0 % colors.count],
                         share: share, trailing: share.formatted(.percent.precision(.fractionLength(0))))
        }
        let report = FinancialReport(title: "Financial Summary", subtitle: "Jan 1, 2024 – Jan 31, 2024 · USD", kind: "Financial summary", sections: [
            .init(title: "Summary", items: [.metrics([
                .init(label: "Income", value: "$4,000.00", tone: .positive),
                .init(label: "Expenses", value: "$1,234.56", tone: .negative),
                .init(label: "Net", value: "$2,765.44", tone: .positive)
            ]), .metrics([
                .init(label: "Spent per day", value: "$39.82", caption: "Average over the month"),
                .init(label: "Spending", value: "12% less", caption: "vs last month", tone: .positive)
            ])]),
            .init(title: "Expense Breakdown", items: [.proportions(categories)] + categories.map(FinancialReport.Item.row)),
            .init(title: "Transactions", items: [.row(.init(title: "Groceries", value: "-$8.00", tone: .negative, color: .food,
                                                            detail: "Jan 3, 2024 at 9:41 AM · Expense", trailing: "Balance $110.00",
                                                            note: String(repeating: "Long receipt note with cafe and travel details. ", count: 60)))]),
            .init(title: "Final Balance", lines: ["Closing balance: $9,876.54"])
        ])
        let data = try ReportPDF.data(for: report)
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount >= 3)
        let text = try #require(pdf.string)
        #expect(text.contains("Closing balance: $9,876.54"))
        #expect(text.contains("Category 70"))
        #expect(text.contains("Page \(pdf.pageCount) of \(pdf.pageCount)"))
        // The long note wraps onto later lines rather than being clipped. Extracted text breaks
        // lines between words, so count a single word.
        #expect(text.components(separatedBy: "travel").count == 61)
        // An opt-in QA path exports the exact renderer output for visual inspection.
        if let path = ProcessInfo.processInfo.environment["WALLET_REPORT_QA_PATH"] {
            try data.write(to: URL(fileURLWithPath: path))
        }
    }
}
