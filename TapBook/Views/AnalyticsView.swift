import Charts
import SwiftData
import SwiftUI

struct AnalyticsView: View {
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var allTransactions: [TransactionRecord]

    @AppStorage("tapbook_exclude_topup_from_total") private var excludeTopUpFromTotal: Bool = true

    @State private var selectedMonth: Date = .now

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

    private var categoryBreakdown: [(category: SpendingCategory, total: Double, ratio: Double)] {
        guard totalSpent > 0 else { return [] }
        let grouped = Dictionary(grouping: effectiveTransactions, by: \.category)
        return grouped.compactMap { key, items in
            let sum = items.reduce(0) { $0 + $1.amount }
            guard sum > 0 else { return nil }
            return (category: key, total: sum, ratio: sum / totalSpent)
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthSelector
                    if totalSpent <= 0 {
                        emptyState
                    } else {
                        summaryMetricsRow
                        categoryChartCard
                        if !accountBreakdown.isEmpty {
                            accountBreakdownCard
                        }
                    }
                }
                .padding()
            }
            .background(TapBookTheme.canvasBackground)
            .navigationTitle(lang.t("消費統計", "Analytics"))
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
            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("總支出", "Total Spent"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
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

            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("筆數 / 自動記帳", "Count / Auto"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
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
    }

    private var categoryChartCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(lang.t("分類佔比", "By Category"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(TapBookTheme.primaryInk)
                Spacer()
                Text(lang.t("\(categoryBreakdown.count) 個分類", "\(categoryBreakdown.count) categories"))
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
            .frame(height: 215)
            .overlay {
                VStack(spacing: 2) {
                    Text(lang.t("總計", "Total"))
                        .font(.caption)
                        .foregroundStyle(TapBookTheme.secondaryInk)
                    Text(lang.formatCurrency(totalSpent))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(TapBookTheme.primaryInk)
                }
            }

            VStack(spacing: 12) {
                ForEach(categoryBreakdown, id: \.category) { item in
                    HStack(spacing: 10) {
                        SolidIconBadge(
                            systemName: item.category.icon,
                            color: item.category.color,
                            size: 32,
                            cornerRadius: 9,
                            font: .caption.weight(.bold)
                        )
                        Text(item.category.displayName(isChinese: lang.isChinese))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(TapBookTheme.primaryInk)
                        Spacer()
                        Text("\(Int(item.ratio * 100))%")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(TapBookTheme.secondaryInk)
                            .frame(width: 40, alignment: .trailing)
                        Text(lang.formatCurrency(item.total))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(TapBookTheme.primaryInk)
                    }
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
                Text(lang.t("本月消費", "Monthly"))
                    .font(.caption)
                    .foregroundStyle(TapBookTheme.secondaryInk)
            }

            VStack(spacing: 14) {
                ForEach(accountBreakdown, id: \.account) { item in
                    let ratio = maxTotal > 0 ? min(max(item.total / maxTotal, 0), 1) : 0
                    let barColor = TapBookTheme.accountColor(for: item.account)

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
                        }

                        GeometryReader { proxy in
                            let fillWidth = proxy.size.width > 0 ? min(max(proxy.size.width * ratio, 8), proxy.size.width) : 0
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(TapBookTheme.cardBorder.opacity(0.45))

                                Capsule()
                                    .fill(barColor.gradient)
                                    .frame(width: fillWidth)
                            }
                        }
                        .frame(height: 10)
                    }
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
