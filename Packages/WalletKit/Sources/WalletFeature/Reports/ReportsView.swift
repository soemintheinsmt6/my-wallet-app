import SwiftUI
import UniformTypeIdentifiers
import WalletDomain

struct ReportsView: View {
    @ObservedObject var records: RecordsViewModel
    @State private var period = Period.monthly
    @State private var date = Date()
    @State private var start = Calendar.current.startOfDay(for: Date())
    @State private var end = Date()
    /// The currency picked in the options; empty until the user picks one.
    @State private var pickedCurrency = ""
    @State private var accountID: UUID?
    @State private var shareURL: URL?
    @State private var exportDescription = ""
    @State private var isExporting = false
    @State private var error: String?
    @Environment(\.mainCurrency) private var mainCurrency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How the figures move when a control changes the report, as Statistics' controls move its
    /// charts; none with Reduce Motion.
    private var changeAnimation: Animation? { reduceMotion ? nil : WalletChartGrid.change }

    private var currencies: [String] { Array(Set(records.accounts.map(\.currencyCode))).sorted() }

    /// The picked currency, else the main currency, else the one most accounts use.
    private var currency: String {
        if currencies.contains(pickedCurrency) { return pickedCurrency }
        let included = records.accounts.filter { !$0.settings.excludeFromStats }
        return included.preferredCurrency(default: mainCurrency)
            ?? records.accounts.preferredCurrency(default: mainCurrency) ?? mainCurrency
    }

    private enum Period: String, CaseIterable, Identifiable {
        case monthly, yearly, custom
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var component: Calendar.Component? {
            switch self {
            case .monthly: .month
            case .yearly: .year
            case .custom: nil
            }
        }
        /// The PDF title uses the original wording, so keep the exported label stable.
        var exportName: String { rawValue.capitalized }
    }

    private var interval: DateInterval {
        guard let component = period.component else {
            return DateInterval(start: Calendar.current.startOfDay(for: start),
                                end: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: max(start, end)))!)
        }
        return Calendar.current.dateInterval(of: component, for: date)!
    }

    private var periodTitle: String {
        period == .yearly
            ? interval.start.formatted(.dateTime.year())
            : interval.start.formatted(.dateTime.month(.wide).year())
    }

    private var subtitle: String {
        "\(interval.start.formatted(date: .abbreviated, time: .omitted)) – \(interval.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))"
    }

    private var selectedAccount: Account? { records.account(accountID) }

    private var statistics: WalletStatistics {
        WalletStatistics.calculate(records: records.records, accounts: records.accounts, categories: records.categories,
                                   filter: StatisticsFilter(interval: interval, currencyCode: currency))
    }

    private var statement: AccountStatement? {
        selectedAccount.map { AccountStatement.calculate(account: $0, records: records.records, interval: interval) }
    }

    // MARK: - Body

    var body: some View {
        WalletGroupedList {
            optionsSection
            if let account = selectedAccount, let statement {
                statementSections(account: account, statement: statement)
            } else {
                summarySections(statistics)
            }
            exportSection
        }
        // The summary's figures and every amount roll up once records are loaded.
        .walletChartsReveal(when: !records.isLoading)
        .navigationTitle("Reports")
        .onChange(of: period) { _, _ in shareURL = nil }
        .onChange(of: date) { _, _ in shareURL = nil }
        .onChange(of: start) { _, _ in shareURL = nil }
        .onChange(of: end) { _, _ in shareURL = nil }
        .onChange(of: currency) { _, _ in shareURL = nil }
        .onChange(of: accountID) { _, _ in shareURL = nil }
    }

    // MARK: - Options

    private var optionsSection: some View {
        Section {
            Picker("Period", selection: $period.animation(changeAnimation)) {
                ForEach(Period.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowInsets(EdgeInsets(top: WalletMetrics.small, leading: WalletMetrics.large,
                                      bottom: WalletMetrics.small, trailing: WalletMetrics.large))

            if period == .custom {
                // Not animated, as in Statistics: the dates change while still being picked.
                DatePicker("From", selection: $start, displayedComponents: .date)
                DatePicker("Through", selection: $end, in: start..., displayedComponents: .date)
            } else if let component = period.component {
                WalletPeriodStepper(title: periodTitle, unit: period == .yearly ? "year" : "month",
                                    date: $date.animation(changeAnimation), component: component)
            }

            WalletMenuPicker("Report", selection: $accountID.animation(changeAnimation),
                             value: records.account(accountID).map { "Statement: \($0.name)" } ?? "Financial summary") {
                Text("Financial summary").tag(nil as UUID?)
                ForEach(records.accounts) { Text("Statement: \($0.name)").tag(Optional($0.id)) }
            }
            if accountID == nil {
                WalletMenuPicker("Currency", selection: Binding(get: { currency }, set: { code in
                    withAnimation(changeAnimation) { pickedCurrency = code }
                }),
                                 value: currency) {
                    ForEach(Array(Set(currencies + [currency])).sorted(), id: \.self) { Text($0).tag($0) }
                }
            }
        } header: {
            Text("Report options")
        } footer: {
            Text(subtitle)
        }
        .disabled(isExporting)
    }

    // MARK: - Financial summary

    @ViewBuilder private func summarySections(_ result: WalletStatistics) -> some View {
        let pace = self.pace
        Section {
            WalletSummaryCard(income: result.income, expenses: result.expenses, currencyCode: currency,
                              dailyAverage: pace.dailyAverage,
                              comparison: .init(label: comparisonLabel, change: pace.change))
        } header: {
            Text("Summary · \(currency)")
        } footer: {
            WalletListFooter(pace.inProgress
                 ? "Spending is compared with the same days of the previous \(comparisonUnit). Transfers, unlinked activity and accounts excluded from stats are left out."
                 : "Transfers, unlinked activity and accounts excluded from stats are left out.")
        }

        categorySection("Expense breakdown", totals: result.expensesByCategory)
        categorySection("Income breakdown", totals: result.incomeByCategory)
    }

    /// Spending per day so far and against the same stretch of the previous period.
    private var pace: (dailyAverage: Decimal, change: Double?, inProgress: Bool) {
        let comparison = PeriodComparison(interval: interval, component: period.component)
        func expenses(_ window: DateInterval) -> Decimal {
            WalletStatistics.calculate(records: records.records, accounts: records.accounts, categories: records.categories,
                                       filter: StatisticsFilter(interval: window, currencyCode: currency,
                                                                granularity: .month)).expenses
        }
        let soFar = expenses(comparison.current)
        return (soFar / Decimal(comparison.elapsedDays),
                PeriodComparison.change(from: expenses(comparison.previous), to: soFar),
                comparison.current.end < interval.end)
    }

    private var comparisonUnit: String {
        switch period {
        case .monthly: "month"
        case .yearly: "year"
        case .custom: "range"
        }
    }

    private var comparisonLabel: String {
        switch period {
        case .monthly: "vs last month"
        case .yearly: "vs last year"
        case .custom: "vs previous \(Int((interval.duration / 86400).rounded())) days"
        }
    }

    /// The comparison in words, for the PDF's spending card.
    private func changeDescription(_ change: Double) -> String {
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        return change > 0 ? "\(percent) more" : "\(percent) less"
    }

    private func categorySection(_ title: String, totals: [CategoryTotal]) -> some View {
        Section(title) {
            if totals.isEmpty {
                Text("No activity in this period.").foregroundStyle(.secondary)
            } else {
                ForEach(totals) { total in
                    HStack(spacing: WalletMetrics.medium) {
                        Circle()
                            .fill(records.category(total.categoryID)?.colorToken.color ?? .gray)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(records.categoryName(total.categoryID)).lineLimit(1)
                        Spacer(minLength: WalletMetrics.small)
                        ReportAmountText(amount: total.amount, currencyCode: currency)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Account statement

    @ViewBuilder private func statementSections(account: Account, statement: AccountStatement) -> some View {
        Section("Balances · \(account.currencyCode)") {
            LabeledContent("Opening") {
                ReportAmountText(amount: statement.openingBalance, currencyCode: account.currencyCode)
            }
            LabeledContent("Closing") {
                ReportAmountText(amount: statement.closingBalance, currencyCode: account.currencyCode)
            }
        }

        Section("Transactions") {
            if statement.entries.isEmpty {
                Text("No records in this period.").foregroundStyle(.secondary)
            } else {
                ForEach(statement.entries, id: \.record.id) { entry in
                    VStack(alignment: .leading, spacing: WalletMetrics.tight) {
                        HStack(spacing: WalletMetrics.small) {
                            Text(records.categoryName(entry.record.draft.categoryID))
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: WalletMetrics.small)
                            WalletAmountText.net(entry.change, currencyCode: account.currencyCode,
                                                 font: .body.weight(.semibold))
                        }
                        HStack {
                            Text(entry.record.draft.date.formatted(date: .abbreviated, time: .shortened))
                            Spacer(minLength: WalletMetrics.small)
                            Text("Balance \(money(entry.balance, account.currencyCode))")
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        if !entry.record.draft.payee.isEmpty || !entry.record.draft.note.isEmpty {
                            Text([entry.record.draft.payee, entry.record.draft.note].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, WalletMetrics.hair)
                    .accessibilityElement(children: .combine)
                }
            }
        }

        Section {
            Text("Balances are reconstructed from opening balances and records, including dated balance adjustments. Transfers use this account's currency.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Export

    private var exportSection: some View {
        Section {
            Button {
                prepare()
            } label: {
                Label("Prepare PDF", systemImage: "doc.richtext")
            }
            .disabled(isExporting)

            if isExporting { ProgressView("Preparing report…") }

            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Share PDF", systemImage: "square.and.arrow.up")
                }
                Text(exportDescription).font(.caption).foregroundStyle(.secondary)
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        } header: {
            Text("Export")
        } footer: {
            WalletListFooter("The PDF mirrors what is shown above. Receipt images are not included.")
        }
    }

    private func prepare() {
        shareURL = nil
        error = nil
        isExporting = true
        let report = report
        Task {
            do {
                let data = try await Task.detached { try ReportPDF.data(for: report) }.value
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WalletReports", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let url = directory.appendingPathComponent("Wallet-Report-\(UUID().uuidString).pdf")
                try data.write(to: url, options: .atomic)
                exportDescription = "\(report.kind) · \(report.title) · \(report.subtitle)"
                shareURL = url
            } catch { self.error = error.localizedDescription }
            isExporting = false
        }
    }

    /// The exported document. The on-screen report renders from the same data directly; this is
    /// the same figures, already formatted, for the PDF to lay out.
    private var report: FinancialReport {
        if let account = selectedAccount, let statement {
            func value(_ amount: Decimal) -> String { money(amount, account.currencyCode) }
            func signed(_ amount: Decimal) -> String { amount > 0 ? "+\(value(amount))" : value(amount) }
            func tone(_ amount: Decimal) -> FinancialReport.Tone { amount > 0 ? .positive : amount < 0 ? .negative : .neutral }
            let change = statement.closingBalance - statement.openingBalance
            let entries: [FinancialReport.Item] = statement.entries.isEmpty
                ? [.note("No records in this period.")]
                : statement.entries.map { entry in
                    let draft = entry.record.draft
                    let note = [draft.payee, draft.note].filter { !$0.isEmpty }.joined(separator: " · ")
                    return .row(.init(title: records.categoryName(draft.categoryID), value: signed(entry.change),
                                      tone: tone(entry.change), color: records.category(draft.categoryID)?.colorToken,
                                      detail: "\(draft.date.formatted(date: .abbreviated, time: .shortened)) · \(draft.kind.title)",
                                      trailing: "Balance \(value(entry.balance))", note: note.isEmpty ? nil : note))
                }
            return FinancialReport(title: account.name, subtitle: "\(subtitle) · \(account.currencyCode)",
                                   kind: "Account statement", sections: [
                .init(title: "Balances", items: [.metrics([
                    .init(label: "Opening", value: value(statement.openingBalance)),
                    .init(label: "Closing", value: value(statement.closingBalance)),
                    .init(label: "Change", value: signed(change), caption: "\(statement.entries.count) records", tone: tone(change))
                ])]),
                .init(title: "Transactions", items: entries),
                .init(title: "About this statement", items: [.note(
                    "Balances are reconstructed from opening balances and records, including dated balance adjustments. "
                        + "Transfers use this account's currency.")])
            ])
        }
        let result = statistics
        let pace = self.pace
        func value(_ amount: Decimal) -> String { money(amount, currency) }
        func rows(_ totals: [CategoryTotal]) -> [FinancialReport.Row] {
            let total = totals.reduce(Decimal.zero) { $0 + $1.amount }
            return totals.map {
                let share = total > 0 ? ($0.amount / total).doubleValue : 0
                return .init(title: records.categoryName($0.categoryID), value: value($0.amount),
                             color: records.category($0.categoryID)?.colorToken, share: share,
                             trailing: share > 0 && share < 0.005 ? "<1%" : share.formatted(.percent.precision(.fractionLength(0))))
            }
        }
        func breakdown(_ totals: [CategoryTotal]) -> [FinancialReport.Item] {
            let rows = rows(totals)
            return rows.isEmpty ? [.note("No activity in this period.")] : [.proportions(rows)] + rows.map(FinancialReport.Item.row)
        }
        let comparison: FinancialReport.Metric = switch pace.change {
        case nil: .init(label: "Spending", value: "—", caption: "Nothing spent in the previous \(comparisonUnit)")
        case let change? where abs(change) < 0.005: .init(label: "Spending", value: "About the same", caption: comparisonLabel)
        case let change?: .init(label: "Spending", value: changeDescription(change),
                                caption: comparisonLabel, tone: change > 0 ? .negative : .positive)
        }
        return FinancialReport(title: period == .custom ? "Custom period" : periodTitle, subtitle: "\(subtitle) · \(currency)",
                               kind: "Financial summary", sections: [
            .init(title: "Summary", items: [
                .metrics([
                    .init(label: "Income", value: value(result.income), tone: .positive),
                    .init(label: "Expenses", value: value(result.expenses), tone: .negative),
                    .init(label: "Net", value: value(result.net), tone: result.net < 0 ? .negative : .positive)
                ]),
                .metrics([
                    .init(label: "Spent per day", value: value(pace.dailyAverage),
                          caption: pace.inProgress ? "So far this \(comparisonUnit)" : "Average over the \(comparisonUnit)"),
                    comparison
                ])
            ]),
            .init(title: "Expense Breakdown", items: breakdown(result.expensesByCategory)),
            .init(title: "Income Breakdown", items: breakdown(result.incomeByCategory)),
            .init(title: "About this report", items: [.note(
                "Transfers, unlinked activity and accounts excluded from stats are omitted. Currency totals are kept separate.")])
        ])
    }

    private func money(_ value: Decimal, _ code: String) -> String { value.walletFormatted(code) }
}

/// An amount in a report row. Rolls up from zero when the screen reveals (see
/// `walletChartsRevealed`) and to the new figure when the period, account or currency changes.
private struct ReportAmountText: View {
    let amount: Decimal
    let currencyCode: String
    @Environment(\.walletChartsRevealed) private var revealed

    var body: some View {
        let shown = revealed ? amount : 0
        Text(shown.walletFormatted(currencyCode))
            .monospacedDigit()
            .lineLimit(1)
            .contentTransition(.numericText(value: shown.doubleValue))
    }
}
