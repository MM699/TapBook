import PhotosUI
import SwiftData
import SwiftUI
import VisionKit

enum HomeFilter: String, CaseIterable, Identifiable {
    case all
    case appleWallet
    case recurring
    case octopus
    case manual

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .all: return isChinese ? "全部" : "All"
        case .appleWallet: return isChinese ? "自動記帳" : "Auto"
        case .recurring: return isChinese ? "定期／訂閱" : "Recurring"
        case .octopus: return isChinese ? "八達通" : "Octopus"
        case .manual: return isChinese ? "手動" : "Manual"
        }
    }
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var allTransactions: [TransactionRecord]

    @Query(sort: \QuickTemplate.sortOrder)
    private var quickTemplates: [QuickTemplate]

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    @Query(sort: \RecurringExpense.nextDueDate)
    private var recurringExpenses: [RecurringExpense]

    @AppStorage("tapbook_monthly_budget") private var monthlyBudget: Double = 8000
    @AppStorage("tapbook_exclude_topup_from_total") private var excludeTopUpFromTotal: Bool = true

    @State private var selectedFilter: HomeFilter = .all
    @State private var searchText: String = ""
    @State private var showingAddSheet = false
    @State private var showingRecurringManager = false
    @State private var editingTransaction: TransactionRecord?
    @State private var toastMessage: String?

    private var currentMonthTransactions: [TransactionRecord] {
        let cal = Calendar.current
        let now = Date.now
        return allTransactions.filter { cal.isDate($0.date, equalTo: now, toGranularity: .month) }
    }

    private var monthlyTotal: Double {
        currentMonthTransactions
            .filter { !excludeTopUpFromTotal || $0.category != .octopusTopUp }
            .reduce(0) { $0 + $1.amount }
    }

    private var autoLoggedCount: Int {
        currentMonthTransactions.filter { $0.source == .appleWallet }.count
    }

    private var filteredTransactions: [TransactionRecord] {
        allTransactions.filter { record in
            let matchesFilter: Bool
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .appleWallet:
                matchesFilter = record.source == .appleWallet
            case .recurring:
                matchesFilter = record.source == .recurring || record.category == .subscription
            case .octopus:
                matchesFilter = record.accountName.localizedCaseInsensitiveContains("八達通") ||
                    record.accountName.localizedCaseInsensitiveContains("octopus")
            case .manual:
                matchesFilter = record.source == .manual
            }

            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesSearch = trimmed.isEmpty ||
                record.merchant.localizedCaseInsensitiveContains(trimmed) ||
                record.accountName.localizedCaseInsensitiveContains(trimmed) ||
                record.note.localizedCaseInsensitiveContains(trimmed)

            return matchesFilter && matchesSearch
        }
    }

    private var groupedTransactions: [(day: Date, items: [TransactionRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: filteredTransactions) { record in
            cal.startOfDay(for: record.date)
        }
        return dict
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(spacing: 16) {
                        monthlyHeroCard
                        recurringOverviewStrip
                        quickTemplatesSection
                        filterBar
                        transactionsListSection
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 108)
                }
                .background(TapBookTheme.canvasBackground)
                .searchable(
                    text: $searchText,
                    prompt: lang.t("搜尋商戶、卡片或備註", "Search merchant, card, or note")
                )

                // Floating Add Button
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: "#2563EB"), Color(hex: "#1D4ED8")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Circle()
                        )
                        .shadow(color: Color(hex: "#1D4ED8").opacity(0.35), radius: 10, y: 5)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 20)
                .accessibilityLabel(lang.t("新增記帳", "Add Expense"))
            }
            .overlay(alignment: .top) {
                if let toastMessage {
                    Text(toastMessage)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.85), in: Capsule())
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .navigationTitle("TapBook")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingRecurringManager = true
                    } label: {
                        Label(
                            lang.t("定期／訂閱", "Subscriptions"),
                            systemImage: "calendar.badge.clock"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                TransactionEditorSheet(transaction: nil)
            }
            .sheet(isPresented: $showingRecurringManager) {
                RecurringExpensesView()
            }
            .sheet(item: $editingTransaction) { record in
                TransactionEditorSheet(transaction: record)
            }
        }
    }

    // MARK: - Recurring & Subscriptions Strip

    private var activeRecurringItems: [RecurringExpense] {
        recurringExpenses.filter(\.isActive)
    }

    private var monthlyRecurringEstimate: Double {
        activeRecurringItems.reduce(0) { partial, item in
            partial + item.frequency.monthlyEquivalent(for: item.amount)
        }
    }

    @ViewBuilder
    private var recurringOverviewStrip: some View {
        Button {
            showingRecurringManager = true
        } label: {
            HStack(spacing: 12) {
                SolidIconBadge(
                    systemName: "repeat.circle.fill",
                    color: TapBookTheme.oceanCyan,
                    size: 40,
                    cornerRadius: 12,
                    font: .title3.weight(.bold)
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(lang.t("定期記帳與訂閱服務", "Recurring & Subscriptions"))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(TapBookTheme.primaryInk)
                        if !activeRecurringItems.isEmpty {
                            Text("\(activeRecurringItems.count)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(TapBookTheme.oceanCyan, in: Capsule())
                        }
                    }

                    if let nextItem = activeRecurringItems.first {
                        Text(lang.t(
                            "下筆：\(nextItem.title) · \(lang.formatCurrency(nextItem.amount, currencyCode: nextItem.currencyCode))（\(nextItem.frequency.shortLabel(isChinese: true))）",
                            "Next: \(nextItem.title) · \(lang.formatCurrency(nextItem.amount, currencyCode: nextItem.currencyCode)) (\(nextItem.frequency.shortLabel(isChinese: false)))"
                        ))
                        .font(.caption)
                        .foregroundStyle(TapBookTheme.secondaryInk)
                        .lineLimit(1)
                    } else {
                        Text(lang.t(
                            "管理每月／每年固定開支、Netflix、iCloud、屋租等自動記帳",
                            "Automate monthly/yearly bills, Netflix, iCloud, rent & more"
                        ))
                        .font(.caption)
                        .foregroundStyle(TapBookTheme.secondaryInk)
                        .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if !activeRecurringItems.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(lang.formatCurrency(monthlyRecurringEstimate))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(TapBookTheme.primaryInk)
                        Text(lang.t("月均固定", "/ month"))
                            .font(.caption2)
                            .foregroundStyle(TapBookTheme.secondaryInk)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TapBookTheme.secondaryInk)
            }
            .padding(14)
            .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(TapBookTheme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Monthly Hero Card

    private var monthlyHeroCard: some View {
        let progress = monthlyBudget > 0 ? min(monthlyTotal / monthlyBudget, 1.0) : 0
        let remaining = max(monthlyBudget - monthlyTotal, 0)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lang.t("今月總支出", "This Month"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                    Text(lang.formatCurrency(monthlyTotal))
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Label(
                        lang.t("\(autoLoggedCount) 筆自動", "\(autoLoggedCount) Auto"),
                        systemImage: "wave.3.right.circle.fill"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(TapBookTheme.amber, in: Capsule())

                    Text(lang.formatMonthTitle(.now))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                }
            }

            if monthlyBudget > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(.white.opacity(0.22))
                            Capsule()
                                .fill(progress >= 0.9 ? TapBookTheme.amber : TapBookTheme.emerald)
                                .frame(width: max(geo.size.width * progress, progress > 0 ? 8 : 0))
                        }
                    }
                    .frame(height: 8)

                    HStack {
                        Text(lang.t(
                            "預算 \(lang.formatCurrency(monthlyBudget))",
                            "Budget \(lang.formatCurrency(monthlyBudget))"
                        ))
                        Spacer()
                        Text(
                            monthlyTotal > monthlyBudget
                            ? lang.t("超支 \(lang.formatCurrency(monthlyTotal - monthlyBudget))", "Over by \(lang.formatCurrency(monthlyTotal - monthlyBudget))")
                            : lang.t("尚餘 \(lang.formatCurrency(remaining))", "\(lang.formatCurrency(remaining)) left")
                        )
                        .fontWeight(.semibold)
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
                }
            }
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [TapBookTheme.midnightNavy, TapBookTheme.cobalt, TapBookTheme.oceanCyan],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .shadow(color: TapBookTheme.cobalt.opacity(0.28), radius: 12, y: 6)
    }

    // MARK: - Quick Templates (Octopus 1-Tap)

    private var quickTemplatesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(lang.t("一鍵快記（八達通 / 常用）", "Quick Tap (Octopus & Frequent)"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TapBookTheme.secondaryInk)
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(quickTemplates) { template in
                        Button {
                            logQuickTemplate(template)
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: template.iconName)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(template.category.color, in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(template.title(isChinese: lang.isChinese))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(TapBookTheme.primaryInk)
                                    Text("\(lang.formatCurrency(template.amount)) · \(template.accountName)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(TapBookTheme.secondaryInk)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(TapBookTheme.cardBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HomeFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        withAnimation(.snappy) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.title(isChinese: lang.isChinese))
                            .font(.subheadline.weight(isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? .white : TapBookTheme.primaryInk)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? TapBookTheme.cobalt : TapBookTheme.cardSurface,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.clear : TapBookTheme.cardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Transactions List

    private var transactionsListSection: some View {
        Group {
            if groupedTransactions.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "creditcard.and.123")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text(lang.t("暫時未有消費紀錄", "No transactions yet"))
                        .font(.headline)
                    Text(lang.t(
                        "撳右下角 + 手動記帳，或者喺「設定」開啟 Apple Wallet 自動記帳。",
                        "Tap + to add manually, or set up Apple Wallet Auto-Log in Settings."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(groupedTransactions, id: \.day) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(lang.formatDayHeader(group.day))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                Spacer()
                                let daySum = group.items
                                    .filter { !excludeTopUpFromTotal || $0.category != .octopusTopUp }
                                    .reduce(0) { $0 + $1.amount }
                                Text(lang.formatCurrency(daySum))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                ForEach(group.items) { record in
                                    TransactionRowView(record: record)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            editingTransaction = record
                                        }
                                        .contextMenu {
                                            Button {
                                                editingTransaction = record
                                            } label: {
                                                Label(lang.t("編輯", "Edit"), systemImage: "pencil")
                                            }
                                            Button(role: .destructive) {
                                                deleteTransaction(record)
                                            } label: {
                                                Label(lang.t("刪除", "Delete"), systemImage: "trash")
                                            }
                                        }

                                    if record.id != group.items.last?.id {
                                        Divider().padding(.leading, 66)
                                    }
                                }
                            }
                            .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(TapBookTheme.cardBorder, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func logQuickTemplate(_ template: QuickTemplate) {
        PersistenceController.shared.ensureAccountExists(named: template.accountName, in: modelContext, saveImmediately: false)
        let record = TransactionRecord(
            amount: template.amount,
            merchant: template.merchant,
            note: template.title(isChinese: lang.isChinese),
            date: .now,
            category: template.category,
            accountName: template.accountName,
            source: .quickTemplate
        )
        modelContext.insert(record)
        try? modelContext.save()

        let feedback = UIImpactFeedbackGenerator(style: .medium)
        feedback.impactOccurred()

        withAnimation {
            toastMessage = lang.t(
                "已記帳：\(template.merchant) \(lang.formatCurrency(template.amount))",
                "Logged: \(template.merchant) \(lang.formatCurrency(template.amount))"
            )
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation {
                toastMessage = nil
            }
        }
    }

    private func deleteTransaction(_ record: TransactionRecord) {
        modelContext.delete(record)
        try? modelContext.save()
    }
}

// MARK: - Transaction Row View

struct TransactionRowView: View {
    @Environment(LanguageStore.self) private var lang
    let record: TransactionRecord

    var body: some View {
        HStack(spacing: 12) {
            SolidIconBadge(
                systemName: record.category.icon,
                color: record.category.color,
                size: 42,
                cornerRadius: 12
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(record.merchant)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(TapBookTheme.primaryInk)
                        .lineLimit(1)
                    if record.source == .appleWallet {
                        Image(systemName: "wave.3.right.circle.fill")
                            .font(.caption)
                            .foregroundStyle(TapBookTheme.cobalt)
                    }
                }
                HStack(spacing: 6) {
                    Text(record.category.displayName(isChinese: lang.isChinese))
                        .font(.caption)
                        .foregroundStyle(TapBookTheme.secondaryInk)
                    AccountPillTag(name: record.accountName)
                    Text("· \(lang.formatTime(record.date))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TapBookTheme.secondaryInk)
                }
                .lineLimit(1)
            }

            Spacer()

            if record.amount == 0 {
                Text(lang.t("待補金額", "Needs Amount"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(TapBookTheme.amber, in: Capsule())
            } else {
                Text("-\(lang.formatCurrency(record.amount, currencyCode: record.currencyCode))")
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(TapBookTheme.primaryInk)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

// MARK: - Add / Edit Transaction Sheet

struct TransactionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    let transaction: TransactionRecord?

    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var note: String = ""
    @State private var date: Date = .now
    @State private var category: SpendingCategory = .dining
    @State private var selectedAccount: String = "現金"
    @State private var currencyCode: String = "HKD"
    @FocusState private var isAmountFocused: Bool

    @State private var showingCameraScanner = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isScanningReceipt = false
    @State private var scanStatusMessage: String?
    @State private var scanStatusIsError = false

    @State private var isRecurring: Bool = false
    @State private var recurrenceFrequency: RecurrenceFrequency = .monthly
    @State private var isSubscription: Bool = false

    var isEditing: Bool { transaction != nil }

    private var parsedAmount: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var currencyPrefix: String {
        currencyCode.isEmpty || currencyCode == "HKD" ? "HK$" : currencyCode
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            isAmountFocused = false
                            if VNDocumentCameraViewController.isSupported {
                                showingCameraScanner = true
                            } else {
                                scanStatusIsError = true
                                scanStatusMessage = lang.t(
                                    "此裝置不支援相機掃描，請使用「相簿讀單」。",
                                    "Camera scanner unavailable on this device. Use 'From Photo'."
                                )
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text.viewfinder")
                                    .font(.subheadline.weight(.bold))
                                Text(lang.t("影相掃描", "Scan Receipt"))
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(TapBookTheme.cobalt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            HStack(spacing: 6) {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.subheadline.weight(.bold))
                                Text(lang.t("相簿讀單", "From Photo"))
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color(hex: "#7C3AED"), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))

                    if isScanningReceipt {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(lang.t("正在本機 OCR 辨識帳單...", "Scanning receipt on-device..."))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(TapBookTheme.secondaryInk)
                        }
                    } else if let scanStatusMessage {
                        Label(
                            scanStatusMessage,
                            systemImage: scanStatusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(scanStatusIsError ? TapBookTheme.amber : TapBookTheme.emerald)
                    }
                } header: {
                    Text(lang.t("AI 本機掃描帳單（免打字）", "On-Device Receipt Scanner"))
                }

                Section(lang.t("金額與商戶", "Amount & Merchant")) {
                    HStack {
                        Text(currencyPrefix)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.secondary)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.weight(.bold))
                            .focused($isAmountFocused)
                    }

                    TextField(lang.t("商戶名稱（例如：大家樂、港鐵）", "Merchant (e.g. Starbucks, MTR)"), text: $merchant)
                        .onChange(of: merchant) { _, newValue in
                            let wasGeneric = transaction.map { Self.genericMerchants.contains($0.merchant) } ?? true
                            if wasGeneric && !newValue.isEmpty {
                                let suggested = PersistenceController.shared.categorize(merchant: newValue, in: modelContext)
                                if suggested != .other {
                                    category = suggested
                                }
                            }
                        }
                }

                Section {
                    Picker(lang.t("分類", "Category"), selection: $category) {
                        ForEach(SpendingCategory.allCases) { cat in
                            Label(cat.displayName(isChinese: lang.isChinese), systemImage: cat.icon)
                                .tag(cat)
                        }
                    }

                    Picker(lang.t("付款帳戶", "Payment Account"), selection: $selectedAccount) {
                        ForEach(accounts) { account in
                            Label(account.name, systemImage: account.iconName)
                                .tag(account.name)
                        }
                        if !selectedAccount.isEmpty && !accounts.contains(where: { $0.name == selectedAccount }) {
                            Label(selectedAccount, systemImage: "creditcard.fill")
                                .tag(selectedAccount)
                        }
                    }

                    DatePicker(lang.t("日期時間", "Date & Time"), selection: $date)
                } header: {
                    Text(lang.t("分類與帳戶", "Category & Account"))
                } footer: {
                    let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty,
                       !Self.genericMerchants.contains(trimmed),
                       let transaction,
                       transaction.category != category {
                        Text(lang.t(
                            "儲存後將自動記住「\(trimmed)」的分類，下次記帳會自動歸類。",
                            "TapBook will remember this category for \"\(trimmed)\" next time."
                        ))
                    }
                }

                Section(lang.t("備註", "Note")) {
                    TextField(lang.t("可留空", "Optional note"), text: $note)
                }

                Section {
                    Toggle(isOn: $isRecurring.animation()) {
                        Label(
                            lang.t("按時自動記帳（每月／每年等）", "Repeat Automatically"),
                            systemImage: "calendar.badge.clock"
                        )
                    }

                    if isRecurring {
                        Picker(lang.t("重複週期", "Frequency"), selection: $recurrenceFrequency) {
                            ForEach(RecurrenceFrequency.allCases) { freq in
                                Text(freq.displayName(isChinese: lang.isChinese)).tag(freq)
                            }
                        }

                        Toggle(isOn: $isSubscription) {
                            Label(
                                lang.t("訂閱服務（Netflix、iCloud 等）", "Subscription Service"),
                                systemImage: "repeat.circle.fill"
                            )
                        }
                        .onChange(of: isSubscription) { _, enabled in
                            if enabled {
                                category = .subscription
                            }
                        }
                    }
                } header: {
                    Text(lang.t("定期記帳與訂閱設定", "Schedule & Subscription"))
                } footer: {
                    if isRecurring {
                        let nextDate = date > .now ? date : recurrenceFrequency.nextDate(after: date)
                        let formattedNext = nextDate.formatted(date: .abbreviated, time: .omitted)
                        if !isEditing && date > .now {
                            Text(lang.t(
                                "將於 \(formattedNext) 起按「\(recurrenceFrequency.displayName(isChinese: true))」自動入帳（今日不會重複記帳）。",
                                "Scheduled to auto-log \(recurrenceFrequency.displayName(isChinese: false).lowercased()) starting \(formattedNext)."
                            ))
                        } else {
                            Text(lang.t(
                                "儲存後會先記今筆，下次自動記帳日期為 \(formattedNext)（\(recurrenceFrequency.displayName(isChinese: true))）。",
                                "Logs this entry now and repeats \(recurrenceFrequency.displayName(isChinese: false).lowercased()) starting \(formattedNext)."
                            ))
                        }
                    }
                }

                if let transaction {
                    Section {
                        Button(role: .destructive) {
                            modelContext.delete(transaction)
                            try? modelContext.save()
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text(lang.t("刪除此紀錄", "Delete Transaction"))
                                Spacer()
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? lang.t("編輯記帳", "Edit Expense") : lang.t("新增記帳", "Add Expense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t("儲存", "Save")) { save() }
                        .disabled((parsedAmount ?? 0) <= 0)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(lang.t("完成", "Done")) {
                        isAmountFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .onAppear {
                if let transaction {
                    amountText = transaction.amount > 0 ? String(format: "%.2f", transaction.amount) : ""
                    merchant = Self.genericMerchants.contains(transaction.merchant) ? "" : transaction.merchant
                    note = Self.cleanedPendingNote(transaction.note)
                    date = transaction.date
                    category = transaction.category
                    selectedAccount = transaction.accountName
                    currencyCode = transaction.currencyCode.isEmpty ? "HKD" : transaction.currencyCode
                    if transaction.amount == 0 {
                        isAmountFocused = true
                    }
                } else {
                    if let firstAccount = accounts.first {
                        selectedAccount = firstAccount.name
                    }
                }
            }
            .fullScreenCover(isPresented: $showingCameraScanner) {
                DocumentCameraView { image in
                    processScannedImage(image)
                }
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                isScanningReceipt = true
                scanStatusMessage = nil
                scanStatusIsError = false
                Task {
                    do {
                        if let data = try await newItem.loadTransferable(type: Data.self),
                           let image = UIImage(data: data) {
                            await MainActor.run {
                                processScannedImage(image)
                            }
                        } else {
                            await MainActor.run {
                                isScanningReceipt = false
                                scanStatusIsError = true
                                scanStatusMessage = lang.t(
                                    "無法讀取相片，請確認相片已從 iCloud 下載後再試。",
                                    "Could not load photo. Make sure it is downloaded from iCloud and try again."
                                )
                            }
                        }
                    } catch {
                        await MainActor.run {
                            isScanningReceipt = false
                            scanStatusIsError = true
                            scanStatusMessage = lang.t(
                                "讀取相片失敗：\(error.localizedDescription)",
                                "Failed to load photo: \(error.localizedDescription)"
                            )
                        }
                    }
                    await MainActor.run {
                        selectedPhotoItem = nil
                    }
                }
            }
        }
    }

    private func processScannedImage(_ image: UIImage) {
        isScanningReceipt = true
        scanStatusMessage = nil
        scanStatusIsError = false
        isAmountFocused = false

        Task {
            do {
                let result = try await ReceiptScannerService.scan(image: image)
                await MainActor.run {
                    isScanningReceipt = false
                    var filledFields: [String] = []

                    if let scannedAmount = result.amount, scannedAmount > 0 {
                        amountText = String(format: "%.2f", scannedAmount)
                        currencyCode = result.currencyCode
                        filledFields.append(lang.t("金額", "amount"))
                    }

                    if let scannedMerchant = result.merchant, !scannedMerchant.isEmpty {
                        merchant = scannedMerchant
                        filledFields.append(lang.t("商戶", "merchant"))
                        let suggested = PersistenceController.shared.categorize(merchant: scannedMerchant, in: modelContext)
                        if suggested != .other {
                            category = suggested
                        }
                    } else {
                        // Try matching any known HK merchant line across the whole receipt
                        for line in result.rawLines {
                            let suggested = PersistenceController.shared.categorize(merchant: line, in: modelContext)
                            if suggested != .other {
                                merchant = line
                                category = suggested
                                filledFields.append(lang.t("商戶", "merchant"))
                                break
                            }
                        }
                    }

                    if let scannedDate = result.date {
                        date = scannedDate
                        filledFields.append(lang.t("日期", "date"))
                    }

                    if let accountHint = result.accountHint {
                        let matched = PersistenceController.shared.matchAccount(for: accountHint, in: modelContext)
                        selectedAccount = matched
                        filledFields.append(lang.t("付款帳戶", "account"))
                    }

                    if filledFields.isEmpty {
                        scanStatusIsError = true
                        scanStatusMessage = lang.t(
                            "未能辨識金額或商戶，請重新影清啲單據或手動輸入。",
                            "Could not detect amount or merchant. Please try a clearer photo or enter manually."
                        )
                    } else {
                        scanStatusIsError = false
                        let joined = filledFields.joined(separator: "、")
                        scanStatusMessage = lang.t(
                            "已自動填入\(joined)，請核對後按儲存！",
                            "Auto-filled \(joined) — please review and tap Save!"
                        )
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            } catch {
                await MainActor.run {
                    isScanningReceipt = false
                    scanStatusIsError = true
                    scanStatusMessage = lang.t(
                        "辨識失敗：\(error.localizedDescription)",
                        "Scan failed: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    private static let genericMerchants: Set<String> = ["Apple Pay", "八達通消費", "Octopus", "PayMe 消費", "AlipayHK 消費"]

    private static func cleanedPendingNote(_ raw: String) -> String {
        raw
            .components(separatedBy: " · ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "待補金額" }
            .joined(separator: " · ")
    }

    private func save() {
        guard let amount = parsedAmount, amount > 0 else { return }
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOctopus = selectedAccount.localizedCaseInsensitiveContains("八達通") ||
            selectedAccount.localizedCaseInsensitiveContains("octopus")

        let finalMerchant: String
        if trimmedMerchant.isEmpty || (isOctopus && trimmedMerchant == "Apple Pay") {
            if isOctopus {
                finalMerchant = lang.t("八達通消費", "Octopus")
            } else if transaction?.source == .appleWallet {
                finalMerchant = "Apple Pay"
            } else {
                finalMerchant = category.displayName(isChinese: lang.isChinese)
            }
        } else if !isOctopus && (trimmedMerchant == "八達通消費" || trimmedMerchant == "Octopus") {
            finalMerchant = "Apple Pay"
        } else {
            finalMerchant = trimmedMerchant
        }

        let cleanedNote = Self.cleanedPendingNote(note)

        if let transaction {
            transaction.amount = amount
            transaction.merchant = finalMerchant
            transaction.note = cleanedNote
            transaction.date = date
            transaction.category = category
            transaction.accountName = selectedAccount
            transaction.currencyCode = currencyCode

            if isRecurring {
                let schedule = RecurringExpense(
                    title: finalMerchant,
                    amount: amount,
                    currencyCode: currencyCode,
                    category: isSubscription ? .subscription : category,
                    accountName: selectedAccount,
                    note: cleanedNote,
                    frequency: recurrenceFrequency,
                    isSubscription: isSubscription,
                    nextDueDate: recurrenceFrequency.nextDate(after: date),
                    lastLoggedDate: date,
                    isActive: true
                )
                modelContext.insert(schedule)
            }
        } else {
            let isFutureStart = isRecurring && date > .now
            if !isFutureStart {
                let freqNote: String
                if isRecurring {
                    let tag = isSubscription
                        ? "訂閱 · \(recurrenceFrequency.shortLabel(isChinese: true))"
                        : "定期 · \(recurrenceFrequency.shortLabel(isChinese: true))"
                    freqNote = cleanedNote.isEmpty ? tag : "\(cleanedNote) · \(tag)"
                } else {
                    freqNote = cleanedNote
                }

                let record = TransactionRecord(
                    amount: amount,
                    merchant: finalMerchant,
                    note: freqNote,
                    date: date,
                    category: category,
                    accountName: selectedAccount,
                    source: isRecurring ? .recurring : .manual,
                    currencyCode: currencyCode
                )
                modelContext.insert(record)
            }

            if isRecurring {
                let schedule = RecurringExpense(
                    title: finalMerchant,
                    amount: amount,
                    currencyCode: currencyCode,
                    category: isSubscription ? .subscription : category,
                    accountName: selectedAccount,
                    note: cleanedNote,
                    frequency: recurrenceFrequency,
                    isSubscription: isSubscription,
                    nextDueDate: isFutureStart ? date : recurrenceFrequency.nextDate(after: date),
                    lastLoggedDate: isFutureStart ? nil : date,
                    isActive: true
                )
                modelContext.insert(schedule)
            }
        }
        PersistenceController.shared.ensureAccountExists(
            named: selectedAccount,
            in: modelContext,
            saveImmediately: false
        )
        try? modelContext.save()

        // Automatically learn merchant -> category for future auto-logging & manual entry
        PersistenceController.shared.learnCategory(
            merchant: finalMerchant,
            category: category,
            in: modelContext
        )

        dismiss()
    }
}
