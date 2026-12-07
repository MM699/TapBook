import SwiftData
import SwiftUI

struct SubscriptionPreset: Identifiable {
    let id: String
    let title: String
    let amount: Double
    let currencyCode: String
    let frequency: RecurrenceFrequency
    let category: SpendingCategory
    let isSubscription: Bool
    let icon: String
    let tintHex: String
}

struct RecurringExpensesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \RecurringExpense.nextDueDate)
    private var allItems: [RecurringExpense]

    @State private var showingAddEditor = false
    @State private var presetToApply: SubscriptionPreset?
    @State private var editingItem: RecurringExpense?
    @State private var toastMessage: String?

    private let presets: [SubscriptionPreset] = [
        SubscriptionPreset(id: "icloud", title: "iCloud+", amount: 23, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "icloud.fill", tintHex: "#0284C7"),
        SubscriptionPreset(id: "netflix", title: "Netflix", amount: 73, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "play.tv.fill", tintHex: "#DC2626"),
        SubscriptionPreset(id: "spotify", title: "Spotify", amount: 68, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "music.note", tintHex: "#16A34A"),
        SubscriptionPreset(id: "youtube", title: "YouTube Premium", amount: 78, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "play.rectangle.fill", tintHex: "#E11D48"),
        SubscriptionPreset(id: "disney", title: "Disney+", amount: 73, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "sparkles.tv.fill", tintHex: "#1D4ED8"),
        SubscriptionPreset(id: "appleone", title: "Apple One", amount: 138, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "apple.logo", tintHex: "#334155"),
        SubscriptionPreset(id: "chatgpt", title: "ChatGPT Plus", amount: 20, currencyCode: "USD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "brain.head.profile", tintHex: "#0F766E"),
        SubscriptionPreset(id: "mobile", title: "手提電話月費", amount: 148, currencyCode: "HKD", frequency: .monthly, category: .subscription, isSubscription: true, icon: "iphone.gen3", tintHex: "#4F46E5"),
        SubscriptionPreset(id: "broadband", title: "家居寬頻", amount: 198, currencyCode: "HKD", frequency: .monthly, category: .bills, isSubscription: true, icon: "wifi", tintHex: "#2563EB"),
        SubscriptionPreset(id: "rent", title: "屋租", amount: 15000, currencyCode: "HKD", frequency: .monthly, category: .bills, isSubscription: false, icon: "house.fill", tintHex: "#EA580C"),
        SubscriptionPreset(id: "gym", title: "健身會籍", amount: 498, currencyCode: "HKD", frequency: .monthly, category: .health, isSubscription: true, icon: "figure.strengthtraining.traditional", tintHex: "#7C3AED"),
        SubscriptionPreset(id: "insurance", title: "保險年費", amount: 6000, currencyCode: "HKD", frequency: .yearly, category: .bills, isSubscription: false, icon: "shield.checkered", tintHex: "#059669")
    ]

    private var activeSubscriptions: [RecurringExpense] {
        allItems.filter { $0.isActive && $0.isSubscription }
    }

    private var activeBills: [RecurringExpense] {
        allItems.filter { $0.isActive && !$0.isSubscription }
    }

    private var pausedItems: [RecurringExpense] {
        allItems.filter { !$0.isActive }
    }

    private var activeItems: [RecurringExpense] {
        allItems.filter(\.isActive)
    }

    private var estMonthlyHKD: Double {
        activeItems
            .filter { $0.currencyCode.isEmpty || $0.currencyCode == "HKD" }
            .reduce(0) { $0 + $1.frequency.monthlyEquivalent(for: $1.amount) }
    }

    private var estYearlyHKD: Double {
        estMonthlyHKD * 12.0
    }

    private var foreignActiveCount: Int {
        activeItems.filter { !$0.currencyCode.isEmpty && $0.currencyCode != "HKD" }.count
    }

    var body: some View {
        NavigationStack {
            List {
                // Hero Fixed Cost Summary Card
                Section {
                    summaryHeroCard
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }

                // Quick Hong Kong Subscription & Bill Presets
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(presets) { preset in
                                Button {
                                    presetToApply = preset
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: preset.icon)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 24, height: 24)
                                            .background(Color(hex: preset.tintHex), in: Circle())
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(preset.title)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(TapBookTheme.primaryInk)
                                            Text(preset.frequency.shortLabel(isChinese: lang.isChinese))
                                                .font(.caption2)
                                                .foregroundStyle(TapBookTheme.secondaryInk)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(TapBookTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(TapBookTheme.cardBorder, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                } header: {
                    Text(lang.t("快速新增常用訂閱／定期開支", "Quick Add Popular Subscriptions & Bills"))
                }

                if allItems.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.largeTitle)
                                .foregroundStyle(TapBookTheme.oceanCyan)
                            Text(lang.t("未有定期記帳或訂閱項目", "No Recurring Expenses Yet"))
                                .font(.headline)
                                .foregroundStyle(TapBookTheme.primaryInk)
                            Text(lang.t(
                                "撳上面嘅常用訂閱（例如 Netflix、iCloud+、屋租）或者右上角 ＋ 新增，到期就會自動幫你入帳！",
                                "Tap a quick preset above or + in the top right to schedule automatic monthly or yearly logging."
                            ))
                            .font(.caption)
                            .foregroundStyle(TapBookTheme.secondaryInk)
                            .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else {
                    if !activeSubscriptions.isEmpty {
                        Section {
                            ForEach(activeSubscriptions) { item in
                                recurringRow(item)
                            }
                        } header: {
                            Text(lang.t("訂閱服務（\(activeSubscriptions.count)）", "Subscriptions (\(activeSubscriptions.count))"))
                        }
                    }

                    if !activeBills.isEmpty {
                        Section {
                            ForEach(activeBills) { item in
                                recurringRow(item)
                            }
                        } header: {
                            Text(lang.t("定期帳單與固定開支（\(activeBills.count)）", "Recurring Bills (\(activeBills.count))"))
                        }
                    }

                    if !pausedItems.isEmpty {
                        Section {
                            ForEach(pausedItems) { item in
                                recurringRow(item)
                                    .opacity(0.62)
                            }
                        } header: {
                            Text(lang.t("已暫停（\(pausedItems.count)）", "Paused (\(pausedItems.count))"))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TapBookTheme.canvasBackground)
            .navigationTitle(lang.t("定期記帳與訂閱", "Recurring & Subscriptions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t("關閉", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddEditor = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.bold)
                    }
                }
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
            .sheet(isPresented: $showingAddEditor) {
                RecurringExpenseEditorSheet(item: nil, preset: nil)
            }
            .sheet(item: $presetToApply) { preset in
                RecurringExpenseEditorSheet(item: nil, preset: preset)
            }
            .sheet(item: $editingItem) { item in
                RecurringExpenseEditorSheet(item: item, preset: nil)
            }
        }
    }

    private var summaryHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lang.t("每月固定開支估算", "Est. Monthly Fixed"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                    Text(lang.formatCurrency(estMonthlyHKD))
                        .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Label(
                        lang.t("\(activeSubscriptions.count) 項訂閱", "\(activeSubscriptions.count) Subs"),
                        systemImage: "repeat.circle.fill"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(TapBookTheme.oceanCyan, in: Capsule())

                    if !activeBills.isEmpty {
                        Text(lang.t("+ \(activeBills.count) 項定期帳單", "+ \(activeBills.count) bills"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.82))
                    }
                }
            }

            HStack {
                Text(lang.t("全年固定總額約 \(lang.formatCurrency(estYearlyHKD))", "Est. Yearly: \(lang.formatCurrency(estYearlyHKD))"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                if foreignActiveCount > 0 {
                    Text(lang.t("另含 \(foreignActiveCount) 項外幣", "+\(foreignActiveCount) FX"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.18), in: Capsule())
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [TapBookTheme.midnightNavy, Color(hex: "#1E3A8A"), Color(hex: "#0369A1")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .shadow(color: TapBookTheme.midnightNavy.opacity(0.28), radius: 10, y: 5)
    }

    @ViewBuilder
    private func recurringRow(_ item: RecurringExpense) -> some View {
        HStack(spacing: 12) {
            SolidIconBadge(
                systemName: item.isSubscription ? "repeat.circle.fill" : item.category.icon,
                color: item.category.color,
                size: 38,
                cornerRadius: 11
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(TapBookTheme.primaryInk)
                        .lineLimit(1)

                    Text(item.frequency.shortLabel(isChinese: lang.isChinese))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(TapBookTheme.cobalt)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TapBookTheme.cobalt.opacity(0.12), in: Capsule())
                }

                HStack(spacing: 6) {
                    AccountPillTag(name: item.accountName)
                    Text(dueCountdownText(for: item))
                        .font(.caption)
                        .foregroundStyle(isDueSoon(item) ? TapBookTheme.amber : TapBookTheme.secondaryInk)
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 2) {
                Text(lang.formatCurrency(item.amount, currencyCode: item.currencyCode))
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(TapBookTheme.primaryInk)
                if item.frequency != .monthly {
                    Text(lang.t(
                        "≈\(lang.formatCurrency(item.frequency.monthlyEquivalent(for: item.amount), currencyCode: item.currencyCode))/月",
                        "≈\(lang.formatCurrency(item.frequency.monthlyEquivalent(for: item.amount), currencyCode: item.currencyCode))/mo"
                    ))
                    .font(.caption2)
                    .foregroundStyle(TapBookTheme.secondaryInk)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            editingItem = item
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                PersistenceController.shared.logRecurringExpenseNow(item, in: modelContext)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                showToast(lang.t("已立即入帳：\(item.title)", "Logged now: \(item.title)"))
            } label: {
                Label(lang.t("立即入帳", "Log Now"), systemImage: "checkmark.circle.fill")
            }
            .tint(TapBookTheme.emerald)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                modelContext.delete(item)
                try? modelContext.save()
            } label: {
                Label(lang.t("刪除", "Delete"), systemImage: "trash")
            }

            Button {
                item.isActive.toggle()
                try? modelContext.save()
            } label: {
                Label(
                    item.isActive ? lang.t("暫停", "Pause") : lang.t("恢復", "Resume"),
                    systemImage: item.isActive ? "pause.circle.fill" : "play.circle.fill"
                )
            }
            .tint(TapBookTheme.amber)
        }
    }

    private func isDueSoon(_ item: RecurringExpense) -> Bool {
        guard item.isActive else { return false }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: item.nextDueDate)).day ?? 99
        return days <= 3
    }

    private func dueCountdownText(for item: RecurringExpense) -> String {
        if !item.isActive {
            return lang.t("已暫停自動記帳", "Paused")
        }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: item.nextDueDate)).day ?? 0
        let dateStr = item.nextDueDate.formatted(date: .abbreviated, time: .omitted)
        if days <= 0 {
            return lang.t("今日到期 (\(dateStr))", "Due today (\(dateStr))")
        } else if days == 1 {
            return lang.t("明日扣帳 (\(dateStr))", "Tomorrow (\(dateStr))")
        } else if days <= 7 {
            return lang.t("\(days) 日後扣帳", "In \(days) days")
        } else {
            return lang.t("下次：\(dateStr)", "Next: \(dateStr)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                if toastMessage == text { toastMessage = nil }
            }
        }
    }
}

// MARK: - Add / Edit Recurring Expense or Subscription Sheet

struct RecurringExpenseEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    let item: RecurringExpense?
    let preset: SubscriptionPreset?

    @State private var title: String = ""
    @State private var amountText: String = ""
    @State private var currencyCode: String = "HKD"
    @State private var frequency: RecurrenceFrequency = .monthly
    @State private var isSubscription: Bool = true
    @State private var category: SpendingCategory = .subscription
    @State private var accountName: String = "現金"
    @State private var nextDueDate: Date = .now
    @State private var note: String = ""
    @State private var isActive: Bool = true
    @State private var logFirstEntryToday: Bool = false

    private let supportedCurrencies = ["HKD", "USD", "TWD", "JPY", "CNY", "GBP", "EUR"]

    private var parsedAmount: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(lang.t("項目與金額", "Service & Amount")) {
                    TextField(lang.t("名稱（例如：Netflix、iCloud+、屋租）", "Name (e.g. Netflix, iCloud+, Rent)"), text: $title)

                    HStack {
                        Picker("", selection: $currencyCode) {
                            ForEach(supportedCurrencies, id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 82)

                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title3.weight(.bold))
                    }
                }

                Section {
                    Toggle(isOn: $isSubscription) {
                        Label(
                            lang.t("訂閱服務（如串流、雲端、會員）", "Subscription Service"),
                            systemImage: "repeat.circle.fill"
                        )
                    }
                    .onChange(of: isSubscription) { _, newValue in
                        if newValue {
                            category = .subscription
                        }
                    }

                    Picker(lang.t("扣帳週期", "Frequency"), selection: $frequency) {
                        ForEach(RecurrenceFrequency.allCases) { freq in
                            Text(freq.displayName(isChinese: lang.isChinese)).tag(freq)
                        }
                    }

                    DatePicker(
                        lang.t("下次入帳日期", "Next Billing Date"),
                        selection: $nextDueDate,
                        displayedComponents: [.date]
                    )

                    if item == nil {
                        Toggle(isOn: $logFirstEntryToday) {
                            Text(lang.t("同時立即記錄第一筆支出", "Also log first payment now"))
                        }
                    } else {
                        Toggle(isOn: $isActive) {
                            Text(lang.t("啟用按時自動記帳", "Active Auto-Logging"))
                        }
                    }
                } header: {
                    Text(lang.t("週期與訂閱設定", "Schedule & Subscription"))
                } footer: {
                    if let amt = parsedAmount, amt > 0, frequency != .monthly {
                        Text(lang.t(
                            "折合月均開支約 \(lang.formatCurrency(frequency.monthlyEquivalent(for: amt), currencyCode: currencyCode))／月。",
                            "Monthly equivalent: ~\(lang.formatCurrency(frequency.monthlyEquivalent(for: amt), currencyCode: currencyCode))/month."
                        ))
                    }
                }

                Section(lang.t("分類與扣帳帳戶", "Category & Account")) {
                    Picker(lang.t("分類", "Category"), selection: $category) {
                        ForEach(SpendingCategory.allCases) { cat in
                            Label(cat.displayName(isChinese: lang.isChinese), systemImage: cat.icon).tag(cat)
                        }
                    }

                    Picker(lang.t("付款帳戶", "Payment Account"), selection: $accountName) {
                        ForEach(accounts) { acc in
                            Label(acc.name, systemImage: acc.iconName).tag(acc.name)
                        }
                        if !accountName.isEmpty && !accounts.contains(where: { $0.name == accountName }) {
                            Label(accountName, systemImage: "creditcard.fill").tag(accountName)
                        }
                    }
                }

                Section(lang.t("備註", "Note")) {
                    TextField(lang.t("例如：家庭方案、自動轉帳", "e.g. Family plan, autopay"), text: $note)
                }

                if let item {
                    Section {
                        Button {
                            PersistenceController.shared.logRecurringExpenseNow(item, in: modelContext)
                            dismiss()
                        } label: {
                            Label(lang.t("立即手動入帳一筆", "Log One Occurrence Now"), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(TapBookTheme.emerald)
                        }

                        Button(role: .destructive) {
                            modelContext.delete(item)
                            try? modelContext.save()
                            dismiss()
                        } label: {
                            Label(lang.t("刪除此定期／訂閱項目", "Delete Schedule"), systemImage: "trash")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(item == nil ? lang.t("新增定期／訂閱", "New Schedule") : lang.t("編輯定期／訂閱", "Edit Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t("儲存", "Save")) { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (parsedAmount ?? 0) <= 0)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(lang.t("完成", "Done")) {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .onAppear {
                if let item {
                    title = item.title
                    amountText = String(format: "%.2f", item.amount)
                    currencyCode = item.currencyCode.isEmpty ? "HKD" : item.currencyCode
                    frequency = item.frequency
                    isSubscription = item.isSubscription
                    category = item.category
                    accountName = item.accountName
                    nextDueDate = item.nextDueDate
                    note = item.note
                    isActive = item.isActive
                } else if let preset {
                    title = preset.title
                    amountText = String(format: "%.2f", preset.amount)
                    currencyCode = preset.currencyCode
                    frequency = preset.frequency
                    isSubscription = preset.isSubscription
                    category = preset.category
                    accountName = accounts.first(where: { $0.type == .creditCard })?.name ?? accounts.first?.name ?? "現金"
                    nextDueDate = Calendar.current.startOfDay(for: .now)
                } else {
                    accountName = accounts.first(where: { $0.type == .creditCard })?.name ?? accounts.first?.name ?? "現金"
                    nextDueDate = Calendar.current.startOfDay(for: .now)
                }
            }
        }
    }

    private func save() {
        guard let amount = parsedAmount, amount > 0 else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        PersistenceController.shared.ensureAccountExists(
            named: accountName,
            in: modelContext,
            saveImmediately: false
        )

        if let item {
            item.title = trimmedTitle
            item.amount = amount
            item.currencyCode = currencyCode
            item.frequency = frequency
            item.isSubscription = isSubscription
            item.category = category
            item.accountName = accountName
            item.nextDueDate = nextDueDate
            item.note = trimmedNote
            item.isActive = isActive
            try? modelContext.save()
        } else {
            let scheduledStart: Date
            let lastLogged: Date?
            if logFirstEntryToday {
                let tag = isSubscription
                    ? "訂閱 · \(frequency.shortLabel(isChinese: true))"
                    : "定期 · \(frequency.shortLabel(isChinese: true))"
                let combinedNote = trimmedNote.isEmpty ? tag : "\(trimmedNote) · \(tag)"
                let firstRecord = TransactionRecord(
                    amount: amount,
                    merchant: trimmedTitle,
                    note: combinedNote,
                    date: .now,
                    category: category,
                    accountName: accountName,
                    source: .recurring,
                    currencyCode: currencyCode
                )
                modelContext.insert(firstRecord)
                scheduledStart = frequency.nextDate(after: nextDueDate)
                lastLogged = .now
            } else {
                scheduledStart = nextDueDate
                lastLogged = nil
            }

            let newItem = RecurringExpense(
                title: trimmedTitle,
                amount: amount,
                currencyCode: currencyCode,
                category: category,
                accountName: accountName,
                note: trimmedNote,
                frequency: frequency,
                isSubscription: isSubscription,
                nextDueDate: scheduledStart,
                lastLoggedDate: lastLogged,
                isActive: true
            )
            modelContext.insert(newItem)
            try? modelContext.save()
            // If user picked today or a past start date without checking logFirstEntryToday, post due entries right away
            if !logFirstEntryToday && scheduledStart <= .now {
                PersistenceController.shared.processDueRecurringExpenses()
            }
        }
        dismiss()
    }
}
