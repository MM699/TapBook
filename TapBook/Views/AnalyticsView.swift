import Charts
import SwiftData
import SwiftUI

enum AnalyticsDrilldown: Identifiable, Hashable {
    case totalSpent
    case allMonthly
    case category(SpendingCategory)
    case account(String)

    var id: String {
        switch self {
        case .totalSpent: return "totalSpent"
        case .allMonthly: return "allMonthly"
        case .category(let cat): return "category_\(cat.rawValue)"
        case .account(let name): return "account_\(name)"
        }
    }
}

struct AnalyticsView: View {
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var allTransactions: [TransactionRecord]

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    @AppStorage("tapbook_exclude_topup_from_total") private var excludeTopUpFromTotal: Bool = true

    @State private var selectedMonth: Date = .now
    @State private var activeDrilldown: AnalyticsDrilldown?
    @State private var selectedChartAngle: Double?

    private var monthTransactions: [TransactionRecord] {
        let cal = Calendar.current
        return allTransactions.filter {
            cal.isDate($0.date, equalTo: selectedMonth, toGranularity: .month)
        }
    }

    private var effectiveTransactions: [TransactionRecord] {
        monthTransactions.filter {
            $0.amount > 0 && (!excludeTopUpFromTotal || $0.category != .octopusTopUp)
        }
    }

    private var totalSpent: Double {
        effectiveTransactions.reduce(0) { $0 + $1.amount }
    }

    private var categoryBreakdown: [(category: SpendingCategory, total: Double, ratio: Double, count: Int)] {
        guard totalSpent > 0 else { return [] }
        let grouped = Dictionary(grouping: effectiveTransactions, by: \.category)
        return grouped.compactMap { key, items in
            let sum = items.reduce(0) { $0 + $1.amount }
            guard sum > 0 else { return nil }
            return (category: key, total: sum, ratio: sum / totalSpent, count: items.count)
        }
        .sorted { $0.total > $1.total }
    }

    private var accountBreakdown: [(account: String, total: Double, count: Int)] {
        let nonZero = monthTransactions.filter { $0.amount > 0 }
        let grouped = Dictionary(grouping: nonZero, by: \.accountName)
        return grouped.compactMap { key, items in
            let sum = items.reduce(0) { $0 + $1.amount }
            guard sum > 0 else { return nil }
            return (account: key, total: sum, count: items.count)
        }
        .sorted { $0.total > $1.total }
    }

    private var autoLoggedRatio: Double {
        guard !monthTransactions.isEmpty else { return 0 }
        let autoCount = monthTransactions.filter { $0.source == .appleWallet }.count
        return Double(autoCount) / Double(monthTransactions.count)
    }

    private func barColor(for accountName: String) -> Color {
        if let matched = accounts.first(where: { $0.name.lowercased() == accountName.lowercased() }) {
            return TapBookTheme.primaryAccentColor(for: matched)
        }
        return TapBookTheme.accountColor(for: accountName)
    }

    private func categoryForChartAngle(_ angleValue: Double) -> SpendingCategory? {
        var cumulative: Double = 0
        for item in categoryBreakdown {
            cumulative += item.total
            if angleValue <= cumulative {
                return item.category
            }
        }
        return categoryBreakdown.last?.category
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthSelector
                    if totalSpent <= 0 && monthTransactions.isEmpty {
                        emptyState
                    } else {
                        summaryMetricsRow
                        if !categoryBreakdown.isEmpty {
                            categoryChartCard
                        }
                        if !accountBreakdown.isEmpty {
                            accountBreakdownCard
                        }
                    }
                }
                .padding()
            }
            .background(TapBookTheme.canvasBackground)
            .navigationTitle(lang.t("消費統計", "Analytics"))
            .sheet(item: $activeDrilldown) { drilldown in
                AnalyticsDetailSheet(
                    drilldown: drilldown,
                    selectedMonth: selectedMonth,
                    excludeTopUpFromTotal: excludeTopUpFromTotal
                )
            }
        }
    }

    private var monthSelector: some View {
        HStack {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.title2)
                    .foregroundStyle(TapBookTheme.cobalt)
            }

            Spacer()
            Text(lang.formatMonthTitle(selectedMonth))
                .font(.headline.weight(.bold))
                .foregroundStyle(TapBookTheme.primaryInk)
            Spacer()

            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.title2)
                    .foregroundStyle(TapBookTheme.cobalt)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(TapBookTheme.cardBorder, lineWidth: 1)
        )
    }

    private var summaryMetricsRow: some View {
        HStack(spacing: 12) {
            Button {
                activeDrilldown = .totalSpent
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(lang.t("總支出", "Total Spent"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.78))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Text(lang.formatCurrency(totalSpent))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(TapBookTheme.midnightNavy, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: TapBookTheme.midnightNavy.opacity(0.22), radius: 8, y: 4)
            }
            .buttonStyle(.plain)

            Button {
                activeDrilldown = .allMonthly
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(lang.t("筆數 / 自動記帳", "Count / Auto"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.82))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    HStack(spacing: 6) {
                        Text(lang.t("\(monthTransactions.count) 筆", "\(monthTransactions.count)"))
                            .foregroundStyle(.white)
                        Text("·")
                            .foregroundStyle(.white.opacity(0.6))
                        Text("\(Int(autoLoggedRatio * 100))%")
                            .foregroundStyle(TapBookTheme.brightEmerald)
                    }
                    .font(.title3.weight(.bold).monospacedDigit())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(TapBookTheme.cobalt, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: TapBookTheme.cobalt.opacity(0.24), radius: 8, y: 4)
            }
            .buttonStyle(.plain)
        }
    }

    private var categoryChartCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(lang.t("分類佔比", "By Category"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(TapBookTheme.primaryInk)
                Spacer()
                Text(lang.t("點按項目睇明細", "Tap item for details"))
                    .font(.caption)
                    .foregroundStyle(TapBookTheme.secondaryInk)
            }

            Chart(categoryBreakdown, id: \.category) { item in
                SectorMark(
                    angle: .value("Amount", item.total),
                    innerRadius: .ratio(0.60),
                    angularInset: 2.5
                )
                .foregroundStyle(item.category.color)
                .cornerRadius(6)
            }
            .chartAngleSelection(value: $selectedChartAngle)
            .onChange(of: selectedChartAngle) { _, newValue in
                guard let newValue, let cat = categoryForChartAngle(newValue) else { return }
                selectedChartAngle = nil
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeDrilldown = .category(cat)
            }
            .frame(height: 215)
            .overlay {
                Button {
                    activeDrilldown = .totalSpent
                } label: {
                    VStack(spacing: 2) {
                        Text(lang.t("總計", "Total"))
                            .font(.caption)
                            .foregroundStyle(TapBookTheme.secondaryInk)
                        Text(lang.formatCurrency(totalSpent))
                            .font(.headline.weight(.bold).monospacedDigit())
                            .foregroundStyle(TapBookTheme.primaryInk)
                    }
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 4) {
                ForEach(categoryBreakdown, id: \.category) { item in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeDrilldown = .category(item.category)
                    } label: {
                        HStack(spacing: 10) {
                            SolidIconBadge(
                                systemName: item.category.icon,
                                color: item.category.color,
                                size: 32,
                                cornerRadius: 9,
                                font: .caption.weight(.bold)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.category.displayName(isChinese: lang.isChinese))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                Text(lang.t("\(item.count) 筆交易", item.count == 1 ? "1 txn" : "\(item.count) txns"))
                                    .font(.caption2)
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                            }
                            Spacer()
                            Text("\(Int(item.ratio * 100))%")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(TapBookTheme.secondaryInk)
                                .frame(width: 38, alignment: .trailing)
                            Text(lang.formatCurrency(item.total))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(TapBookTheme.primaryInk)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TapBookTheme.secondaryInk.opacity(0.75))
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(TapBookTheme.cardBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    private var accountBreakdownCard: some View {
        let maxTotal = accountBreakdown.first?.total ?? 1

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(lang.t("按帳戶／卡片分析", "By Card / Account"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(TapBookTheme.primaryInk)
                Spacer()
                Text(lang.t("點按睇明細", "Tap for details"))
                    .font(.caption)
                    .foregroundStyle(TapBookTheme.secondaryInk)
            }

            VStack(spacing: 10) {
                ForEach(accountBreakdown, id: \.account) { item in
                    let ratio = maxTotal > 0 ? min(max(item.total / maxTotal, 0), 1) : 0
                    let fillTint = barColor(for: item.account)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeDrilldown = .account(item.account)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(item.account)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Text(lang.t("\(item.count) 筆", item.count == 1 ? "1 txn" : "\(item.count) txns"))
                                    .font(.caption2)
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                                    .fixedSize()

                                Spacer(minLength: 8)

                                Text(lang.formatCurrency(item.total))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                    .fixedSize()

                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(TapBookTheme.secondaryInk.opacity(0.75))
                            }

                            GeometryReader { proxy in
                                let fillWidth = proxy.size.width > 0 ? min(max(proxy.size.width * ratio, 8), proxy.size.width) : 0
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(TapBookTheme.cardBorder.opacity(0.45))

                                    Capsule()
                                        .fill(fillTint.gradient)
                                        .frame(width: fillWidth)
                                }
                            }
                            .frame(height: 10)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(TapBookTheme.cardBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.pie.fill")
                .font(.system(size: 42))
                .foregroundStyle(TapBookTheme.cobalt)
            Text(lang.t("今個月暫無消費數據", "No data for this month"))
                .font(.headline)
                .foregroundStyle(TapBookTheme.primaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(TapBookTheme.cardBorder, lineWidth: 1)
        )
    }

    private func shiftMonth(by value: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: value, to: selectedMonth) {
            selectedMonth = next
        }
    }
}

// MARK: - Analytics Drill-Down Detail Sheet

struct AnalyticsDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var allTransactions: [TransactionRecord]

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    let drilldown: AnalyticsDrilldown
    let selectedMonth: Date
    let excludeTopUpFromTotal: Bool

    @State private var showAutoOnly = false
    @State private var editingTransaction: TransactionRecord?

    private var matchingTransactions: [TransactionRecord] {
        let cal = Calendar.current
        let inMonth = allTransactions.filter {
            cal.isDate($0.date, equalTo: selectedMonth, toGranularity: .month)
        }

        switch drilldown {
        case .totalSpent:
            return inMonth.filter {
                $0.amount > 0 && (!excludeTopUpFromTotal || $0.category != .octopusTopUp)
            }
        case .allMonthly:
            if showAutoOnly {
                return inMonth.filter { $0.source == .appleWallet }
            }
            return inMonth
        case .category(let category):
            return inMonth.filter { $0.amount > 0 && $0.category == category }
        case .account(let accountName):
            return inMonth.filter { $0.amount > 0 && $0.accountName == accountName }
        }
    }

    private var groupedByDay: [(day: Date, items: [TransactionRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: matchingTransactions) { cal.startOfDay(for: $0.date) }
        return dict
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    private var filteredTotal: Double {
        matchingTransactions.reduce(0) { $0 + $1.amount }
    }

    private var averageAmount: Double {
        guard !matchingTransactions.isEmpty else { return 0 }
        return filteredTotal / Double(matchingTransactions.count)
    }

    private var headerTitle: String {
        switch drilldown {
        case .totalSpent:
            return lang.t("總支出明細", "Total Spending Details")
        case .allMonthly:
            return lang.t("本月全部交易", "Monthly Transactions")
        case .category(let cat):
            return cat.displayName(isChinese: lang.isChinese)
        case .account(let name):
            return name
        }
    }

    private var headerIcon: String {
        switch drilldown {
        case .totalSpent: return "dollarsign.circle.fill"
        case .allMonthly: return "list.bullet.rectangle.portrait.fill"
        case .category(let cat): return cat.icon
        case .account(let name):
            return accounts.first(where: { $0.name.lowercased() == name.lowercased() })?.iconName ?? "creditcard.fill"
        }
    }

    private var headerAccent: Color {
        switch drilldown {
        case .totalSpent: return TapBookTheme.midnightNavy
        case .allMonthly: return TapBookTheme.cobalt
        case .category(let cat): return cat.color
        case .account(let name):
            if let matched = accounts.first(where: { $0.name.lowercased() == name.lowercased() }) {
                return TapBookTheme.primaryAccentColor(for: matched)
            }
            return TapBookTheme.accountColor(for: name)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Summary Banner
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            SolidIconBadge(
                                systemName: headerIcon,
                                color: .white.opacity(0.22),
                                size: 42,
                                cornerRadius: 12,
                                font: .title3.weight(.bold)
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(headerTitle)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.white)
                                Text(lang.formatMonthTitle(selectedMonth))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.84))
                            }
                            Spacer()
                        }

                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("合共金額", "Total"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                Text(lang.formatCurrency(filteredTotal))
                                    .font(.title2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(lang.t("共 \(matchingTransactions.count) 筆", "\(matchingTransactions.count) txns"))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                if !matchingTransactions.isEmpty {
                                    Text(lang.t("平均 \(lang.formatCurrency(averageAmount))／筆", "Avg \(lang.formatCurrency(averageAmount))"))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.84))
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        LinearGradient(
                            colors: [headerAccent, headerAccent.opacity(0.82)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

                    if case .allMonthly = drilldown {
                        Picker("", selection: $showAutoOnly) {
                            Text(lang.t("全部紀錄", "All")).tag(false)
                            Text(lang.t("僅自動記帳", "Auto-Logged Only")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }

                if matchingTransactions.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.title)
                                .foregroundStyle(TapBookTheme.secondaryInk)
                            Text(lang.t("此項目暫無交易紀錄", "No transactions in this item"))
                                .font(.subheadline)
                                .foregroundStyle(TapBookTheme.secondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                    }
                } else {
                    ForEach(groupedByDay, id: \.day) { group in
                        Section {
                            ForEach(group.items) { record in
                                TransactionRowView(record: record)
                                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        editingTransaction = record
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            modelContext.delete(record)
                                            try? modelContext.save()
                                        } label: {
                                            Label(lang.t("刪除", "Delete"), systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            let daySum = group.items.reduce(0) { $0 + $1.amount }
                            HStack {
                                Text(lang.formatDayHeader(group.day))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                                Spacer()
                                Text(lang.formatCurrency(daySum))
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TapBookTheme.canvasBackground)
            .navigationTitle(headerTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t("完成", "Done")) { dismiss() }
                }
            }
            .sheet(item: $editingTransaction) { record in
                TransactionEditorSheet(transaction: record)
            }
        }
    }
}
