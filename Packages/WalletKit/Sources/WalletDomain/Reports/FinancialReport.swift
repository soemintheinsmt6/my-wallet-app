import Foundation

public struct StatementEntry: Identifiable, Sendable {
    public let record: WalletRecord
    public let change: Decimal
    public let balance: Decimal
    public var id: UUID { record.id }
}

public struct AccountStatement: Sendable {
    public let account: Account
    public let openingBalance: Decimal
    public let closingBalance: Decimal
    public let entries: [StatementEntry]

    public static func calculate(account: Account, records: [WalletRecord], interval: DateInterval) -> AccountStatement {
        func change(_ record: WalletRecord) -> Decimal {
            var result: Decimal = 0
            if record.draft.accountID == account.id {
                result += record.draft.kind == .income ? record.draft.amount : -record.draft.amount
            }
            if record.draft.kind == .transfer && record.draft.destinationAccountID == account.id {
                result += record.draft.receivedAmount ?? record.draft.amount
            }
            return result
        }
        let matching = records.filter { $0.draft.accountID == account.id || $0.draft.destinationAccountID == account.id }.sorted {
            $0.draft.date == $1.draft.date ? $0.id.uuidString < $1.id.uuidString : $0.draft.date < $1.draft.date
        }
        let base = account.settings.currentBalance - matching.reduce(Decimal.zero) { $0 + change($1) }
        let opening = base + matching.filter { $0.draft.date < interval.start }.reduce(Decimal.zero) { $0 + change($1) }
        var balance = opening
        let entries = matching.filter { $0.draft.date >= interval.start && $0.draft.date < interval.end }.map { record in
            let delta = change(record)
            balance += delta
            return StatementEntry(record: record, change: delta, balance: balance)
        }
        return AccountStatement(account: account, openingBalance: opening, closingBalance: balance, entries: entries)
    }
}

/// A report as the PDF lays it out: already formatted text, grouped into sections of figures,
/// rows and notes, so the renderer only decides how things look.
public struct FinancialReport: Sendable {
    public let title: String
    public let subtitle: String
    /// A short label above the title, such as "Financial summary" or "Account statement".
    public let kind: String
    public let sections: [Section]

    /// How a figure reads: money in, money out, or neither.
    public enum Tone: Sendable { case neutral, positive, negative }

    /// A headline figure, shown as a card.
    public struct Metric: Sendable {
        public let label: String
        public let value: String
        public let caption: String?
        public let tone: Tone
        public init(label: String, value: String, caption: String? = nil, tone: Tone = .neutral) {
            self.label = label; self.value = value; self.caption = caption; self.tone = tone
        }
    }

    /// One line of a table: a category total or a statement entry.
    public struct Row: Sendable {
        public let title: String
        public let value: String
        public let tone: Tone
        /// The category's color, drawn as a dot and on the share bar.
        public let color: CategoryColor?
        /// The row's part of the whole, 0...1, drawn as a bar.
        public let share: Double?
        /// One muted line under the title, used when there is no share bar.
        public let detail: String?
        /// Muted text under the value, such as a percentage or running balance.
        public let trailing: String?
        /// Free text such as a payee and note, wrapped in full.
        public let note: String?
        public init(title: String, value: String, tone: Tone = .neutral, color: CategoryColor? = nil, share: Double? = nil,
                    detail: String? = nil, trailing: String? = nil, note: String? = nil) {
            self.title = title; self.value = value; self.tone = tone; self.color = color; self.share = share
            self.detail = detail; self.trailing = trailing; self.note = note
        }
    }

    public enum Item: Sendable {
        /// Cards laid out side by side, up to three a line.
        case metrics([Metric])
        /// One stacked bar of the rows' shares, with no text of its own.
        case proportions([Row])
        case row(Row)
        case paragraph(String)
        /// Small muted text, for methods and empty states.
        case note(String)
    }

    public struct Section: Sendable {
        public let title: String
        public let items: [Item]
        public init(title: String, items: [Item]) { self.title = title; self.items = items }
        /// A section of plain paragraphs.
        public init(title: String, lines: [String]) { self.init(title: title, items: lines.map(Item.paragraph)) }
    }

    public init(title: String, subtitle: String, kind: String = "Financial report", sections: [Section]) {
        self.title = title; self.subtitle = subtitle; self.kind = kind; self.sections = sections
    }
}
