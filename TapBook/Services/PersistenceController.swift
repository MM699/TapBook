import Foundation
import SwiftData
import UserNotifications

@MainActor
final class PersistenceController {
    static let shared = PersistenceController()

    let container: ModelContainer

    private init() {
        let schema = Schema([
            TransactionRecord.self,
            PaymentAccount.self,
            MerchantRule.self,
            QuickTemplate.self,
            RecurringExpense.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            self.container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create TapBook ModelContainer: \(error)")
        }
        seedInitialDataIfNeeded()
        migrateDefaultOctopusRulesIfNeeded()
        migrateAppleStoreRuleIfNeeded()
        migrateOctopusApplePayTitlesIfNeeded()
        migrateGenericCardKeywordsIfNeeded()
        migrateWalletCardMerchantCleanupIfNeeded()
        migrateSubscriptionRulesIfNeeded()
        syncMissingAccountsFromExistingTransactions()
        processDueRecurringExpenses()
    }

    // MARK: - Recurring Expenses & Subscriptions Scheduler

    private func migrateSubscriptionRulesIfNeeded() {
        let migrationKey = "tapbook_migrated_subscription_rules_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext
        let existingRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        let existingKeywords = Set(existingRules.map { $0.keyword.lowercased() })

        let subscriptionKeywords = [
            "netflix", "spotify", "disney", "youtube", "icloud", "apple one", "apple music",
            "chatgpt", "openai", "claude", "google one", "adobe", "microsoft 365",
            "kkbox", "moov", "now tv", "viu", "hkbn", "netvigator", "csl", "smartone", "3hk"
        ]

        var didModify = false
        for kw in subscriptionKeywords where !existingKeywords.contains(kw) {
            context.insert(MerchantRule(keyword: kw, category: .subscription, isDefault: true))
            didModify = true
        }
        if didModify {
            try? context.save()
        }
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    /// Automatically posts any active recurring expenses or subscriptions whose nextDueDate has arrived.
    @discardableResult
    func processDueRecurringExpenses(now: Date = .now) -> Int {
        let context = container.mainContext
        guard let items = try? context.fetch(FetchDescriptor<RecurringExpense>()) else { return 0 }

        var postedCount = 0
        var postedTitles: [String] = []
        let maxCatchUpCycles = 24

        for item in items where item.isActive {
            var cycles = 0
            while item.nextDueDate <= now && cycles < maxCatchUpCycles {
                let dueDate = item.nextDueDate
                let freqTag = item.isSubscription
                    ? "訂閱 · \(item.frequency.shortLabel(isChinese: true))"
                    : "定期 · \(item.frequency.shortLabel(isChinese: true))"
                let combinedNote = item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? freqTag
                    : "\(item.note) · \(freqTag)"

                ensureAccountExists(named: item.accountName, in: context, saveImmediately: false)
                let record = TransactionRecord(
                    amount: item.amount,
                    merchant: item.title,
                    note: combinedNote,
                    date: dueDate,
                    category: item.category,
                    accountName: item.accountName,
                    source: .recurring,
                    currencyCode: item.currencyCode
                )
                context.insert(record)

                item.lastLoggedDate = dueDate
                item.nextDueDate = item.frequency.nextDate(after: dueDate)
                postedCount += 1
                if !postedTitles.contains(item.title) {
                    postedTitles.append(item.title)
                }
                cycles += 1
            }
        }

        if postedCount > 0 {
            try? context.save()
            sendRecurringPostedNotification(count: postedCount, titles: postedTitles)
        }
        return postedCount
    }

    /// Manually logs one occurrence of a recurring expense immediately and advances its next due date.
    func logRecurringExpenseNow(_ item: RecurringExpense, in context: ModelContext, at date: Date = .now) {
        let freqTag = item.isSubscription
            ? "訂閱 · \(item.frequency.shortLabel(isChinese: true))"
            : "定期 · \(item.frequency.shortLabel(isChinese: true))"
        let combinedNote = item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? freqTag
            : "\(item.note) · \(freqTag)"

        ensureAccountExists(named: item.accountName, in: context, saveImmediately: false)
        let record = TransactionRecord(
            amount: item.amount,
            merchant: item.title,
            note: combinedNote,
            date: date,
            category: item.category,
            accountName: item.accountName,
            source: .recurring,
            currencyCode: item.currencyCode
        )
        context.insert(record)
        item.lastLoggedDate = date
        if item.nextDueDate <= date {
            item.nextDueDate = item.frequency.nextDate(after: date)
        }
        try? context.save()
    }

    private func sendRecurringPostedNotification(count: Int, titles: [String]) {
        let content = UNMutableNotificationContent()
        content.title = "TapBook 定期／訂閱已自動入帳"
        let summary = titles.prefix(3).joined(separator: "、")
        content.body = count == 1
            ? "已自動記錄：\(summary)"
            : "已自動記錄 \(count) 筆固定支出：\(summary)"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "tapbook.recurring.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// Ensures every account name already seen in historical transactions has a PaymentAccount card.
    func syncMissingAccountsFromExistingTransactions() {
        let context = container.mainContext
        guard let records = try? context.fetch(FetchDescriptor<TransactionRecord>()) else { return }
        var didCreate = false
        for record in records {
            let trimmed = record.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if ensureAccountExists(named: trimmed, in: context, saveImmediately: false) {
                didCreate = true
            }
        }
        if didCreate {
            try? context.save()
        }
    }

    @discardableResult
    func ensureAccountExists(named rawName: String, in context: ModelContext, saveImmediately: Bool = true) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let descriptor = FetchDescriptor<PaymentAccount>(sortBy: [SortDescriptor(\.sortOrder)])
        let existing = (try? context.fetch(descriptor)) ?? []

        // Already exists by exact case-insensitive name
        if existing.contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            return false
        }

        let profile = Self.inferredAccountProfile(for: trimmed)
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let newAccount = PaymentAccount(
            name: trimmed,
            walletMatchKeywords: profile.keywords,
            type: profile.type,
            colorHex: profile.colorHex,
            iconName: profile.iconName,
            sortOrder: nextOrder
        )
        context.insert(newAccount)
        if saveImmediately {
            try? context.save()
        }
        return true
    }

    private static func inferredAccountProfile(for name: String) -> (type: AccountType, colorHex: String, iconName: String, keywords: String) {
        let lower = name.lowercased()
        let skinGradient = TapBookTheme.matchingHKCardSkin(for: name)?.storageString

        if lower.contains("八達通") || lower.contains("octopus") {
            return (.octopus, skinGradient ?? "#C2410C,#EA580C,#F59E0B", "wave.3.right", "octopus,八達通")
        }
        if lower.contains("payme") {
            return (.fps, skinGradient ?? "#881337,#E11D48,#F43F5E", "qrcode", "payme")
        }
        if lower.contains("alipay") || lower.contains("支付寶") {
            return (.fps, skinGradient ?? "#1E40AF,#0284C7,#0EA5E9", "qrcode", "alipay,alipayhk,支付寶")
        }
        if lower.contains("paypal") {
            return (.fps, skinGradient ?? "#1E3A8A,#1D4ED8,#0284C7", "globe", "paypal")
        }
        if lower.contains("現金") || lower.contains("cash") {
            return (.cash, skinGradient ?? "#065F46,#059669,#10B981", "banknote.fill", "cash,現金")
        }
        if lower.contains("hsbc") || lower.contains("滙豐") || lower.contains("匯豐") {
            return (.creditCard, skinGradient ?? "#881337,#DC2626,#1F2937", "creditcard.fill", "hsbc,滙豐")
        }
        if lower.contains("hang seng") || lower.contains("恒生") || lower.contains("mmpower") {
            return (.creditCard, skinGradient ?? "#064E3B,#059669,#10B981", "creditcard.fill", "hang seng,恒生")
        }
        if lower.contains("amex") || lower.contains("american express") || lower == "ae" || lower.contains("美國運通") || lower.contains("explorer") {
            return (.creditCard, skinGradient ?? "#075985,#0284C7,#38BDF8", "creditcard.fill", "amex,american express,ae,美國運通")
        }
        if lower.contains("citi") {
            return (.creditCard, skinGradient ?? "#0F172A,#1D4ED8,#0EA5E9", "creditcard.fill", "citi,citibank")
        }
        if lower.contains("standard chartered") || lower.contains("scb") || lower.contains("渣打") || lower.contains("cathay") {
            return (.creditCard, skinGradient ?? "#0F172A,#0F766E,#0284C7", "creditcard.fill", "scb,standard chartered,渣打")
        }
        if lower.contains("bochk") || lower.contains("中銀") {
            return (.creditCard, skinGradient ?? "#450A0A,#991B1B,#B45309", "creditcard.fill", "bochk,中銀")
        }
        if lower.contains("mox") {
            return (.creditCard, skinGradient ?? "#0F4C5C,#0D9488,#06B6D4", "creditcard.fill", "mox")
        }
        if lower.contains("dbs") {
            return (.creditCard, skinGradient ?? "#111827,#27272A,#B91C1C", "creditcard.fill", "dbs")
        }
        if lower.contains("za") {
            return (.creditCard, skinGradient ?? "#065F46,#16A34A,#22C55E", "creditcard.fill", "za")
        }
        let gradientPalettes = [
            "#0F172A,#1D4ED8,#0284C7",
            "#1E1B4B,#5B21B6,#7C3AED",
            "#082F49,#0369A1,#06B6D4",
            "#064E3B,#0F766E,#14B8A6",
            "#450A0A,#991B1B,#DC2626",
            "#431407,#C2410C,#EA580C"
        ]
        let chosen = skinGradient ?? gradientPalettes[abs(lower.hashValue) % gradientPalettes.count]
        return (.creditCard, chosen, "creditcard.fill", lower)
    }

    private func migrateWalletCardMerchantCleanupIfNeeded() {
        let migrationKey = "tapbook_migrated_wallet_card_cleanup_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext

        // Add "宜家" shopping rule if missing
        let ruleDesc = FetchDescriptor<MerchantRule>()
        if let rules = try? context.fetch(ruleDesc) {
            if !rules.contains(where: { $0.keyword.lowercased() == "宜家" }) {
                context.insert(MerchantRule(keyword: "宜家", category: .shopping, isDefault: true))
            }
        }

        // Clean up any existing records where accountName accidentally concatenated "<Bank> <Merchant> <Amount>"
        let recDesc = FetchDescriptor<TransactionRecord>()
        if let records = try? context.fetch(recDesc) {
            var didModify = false
            for record in records where record.merchant == "Apple Pay" && record.accountName.contains("$") {
                let raw = record.accountName
                if let parsed = NotificationParser.parse(
                    title: raw.hasPrefix("American Express") ? "American Express" : (raw.components(separatedBy: " ").first ?? ""),
                    body: raw
                        .replacingOccurrences(of: "American Express ", with: "")
                        .replacingOccurrences(of: "HSBC ", with: "")
                ) {
                    record.merchant = parsed.merchant
                    record.accountName = matchAccount(for: parsed.accountHint, in: context)
                    let cat = categorize(merchant: record.merchant, in: context)
                    if cat != .other {
                        record.category = cat
                    }
                    didModify = true
                }
            }
            if didModify {
                try? context.save()
            }
        }
        try? context.save()
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    private func migrateGenericCardKeywordsIfNeeded() {
        let migrationKey = "tapbook_migrated_generic_card_keywords_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext
        let descriptor = FetchDescriptor<PaymentAccount>()
        if let accounts = try? context.fetch(descriptor) {
            var didModify = false
            for account in accounts {
                if account.name == "Visa" && account.walletMatchKeywords.lowercased().contains("hang seng") {
                    account.walletMatchKeywords = "visa"
                    didModify = true
                } else if account.name == "Mastercard" && account.walletMatchKeywords.lowercased().contains("mox") {
                    account.walletMatchKeywords = "mastercard,master"
                    didModify = true
                }
            }
            if didModify {
                try? context.save()
            }
        }
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    private func migrateOctopusApplePayTitlesIfNeeded() {
        let migrationKey = "tapbook_migrated_octopus_titles_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext
        let descriptor = FetchDescriptor<TransactionRecord>()
        if let records = try? context.fetch(descriptor) {
            var didModify = false
            for record in records {
                let isOctopus = record.accountName.localizedCaseInsensitiveContains("八達通") ||
                    record.accountName.localizedCaseInsensitiveContains("octopus")
                if isOctopus && record.merchant == "Apple Pay" {
                    record.merchant = "八達通消費"
                    if record.category == .shopping {
                        record.category = .other
                    }
                    didModify = true
                }
                if record.amount > 0 && record.note.contains("待補金額") {
                    record.note = record.note
                        .components(separatedBy: " · ")
                        .filter { !$0.isEmpty && $0 != "待補金額" }
                        .joined(separator: " · ")
                    didModify = true
                }
            }
            if didModify {
                try? context.save()
            }
        }
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    private func migrateAppleStoreRuleIfNeeded() {
        let migrationKey = "tapbook_migrated_apple_store_rule_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext
        let descriptor = FetchDescriptor<MerchantRule>()
        if let rules = try? context.fetch(descriptor) {
            var didModify = false
            for rule in rules where rule.isDefault && rule.keyword.lowercased() == "apple" {
                rule.keyword = "apple store"
                didModify = true
            }
            if didModify {
                try? context.save()
            }
        }
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    // MARK: - Shortcuts Debug Log

    private static let debugLogKey = "tapbook_shortcuts_debug_log"

    func appendDebugLog(_ entry: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss"
        let line = "[\(formatter.string(from: .now))] \(entry)"
        var logs = UserDefaults.standard.stringArray(forKey: Self.debugLogKey) ?? []
        logs.insert(line, at: 0)
        if logs.count > 15 {
            logs = Array(logs.prefix(15))
        }
        UserDefaults.standard.set(logs, forKey: Self.debugLogKey)
    }

    func fetchDebugLogs() -> [String] {
        UserDefaults.standard.stringArray(forKey: Self.debugLogKey) ?? []
    }

    func clearDebugLogs() {
        UserDefaults.standard.removeObject(forKey: Self.debugLogKey)
    }

    private func migrateDefaultOctopusRulesIfNeeded() {
        let migrationKey = "tapbook_migrated_octopus_rules_v1"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let context = container.mainContext
        let descriptor = FetchDescriptor<MerchantRule>()
        if let rules = try? context.fetch(descriptor) {
            let legacyKeywords: Set<String> = ["octopus", "八達通"]
            var didModify = false
            for rule in rules where rule.isDefault && legacyKeywords.contains(rule.keyword.lowercased()) {
                context.delete(rule)
                didModify = true
            }

            let existing = Set(rules.map { $0.keyword.lowercased() })
            for keyword in ["add value", "top up", "top-up", "aavs", "增值"] where !existing.contains(keyword) {
                context.insert(MerchantRule(keyword: keyword, category: .octopusTopUp, isDefault: true))
                didModify = true
            }
            if didModify {
                try? context.save()
            }
        }
        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    func seedInitialDataIfNeeded() {
        let context = container.mainContext

        // 1. Seed minimal baseline account only (Cash) — all Apple Pay / e-wallet cards
        //    are auto-discovered on first real payment so every user sees only their own cards.
        let accountDescriptor = FetchDescriptor<PaymentAccount>()
        if (try? context.fetchCount(accountDescriptor)) == 0 {
            context.insert(PaymentAccount(
                name: "現金",
                walletMatchKeywords: "cash,現金",
                type: .cash,
                colorHex: "#059669",
                iconName: "banknote.fill",
                sortOrder: 0
            ))
        }

        // 2. Seed Default Hong Kong Merchant Categorization Rules
        let ruleDescriptor = FetchDescriptor<MerchantRule>()
        if (try? context.fetchCount(ruleDescriptor)) == 0 {
            let rules: [(String, SpendingCategory)] = [
                // Coffee & Drinks
                ("starbucks", .coffee),
                ("pacific coffee", .coffee),
                ("arabica", .coffee),
                ("heytea", .coffee),
                ("喜茶", .coffee),
                ("天仁茗茶", .coffee),
                ("coffee", .coffee),
                ("cafe", .coffee),
                // Dining
                ("mcdonald", .dining),
                ("麥當勞", .dining),
                ("kfc", .dining),
                ("大家樂", .dining),
                ("cafe de coral", .dining),
                ("大快活", .dining),
                ("fairwood", .dining),
                ("美心", .dining),
                ("maxim", .dining),
                ("譚仔", .dining),
                ("tamjai", .dining),
                ("sushiro", .dining),
                ("壽司郎", .dining),
                ("foodpanda", .dining),
                ("deliveroo", .dining),
                ("keeta", .dining),
                ("吉野家", .dining),
                ("薩莉亞", .dining),
                ("saizeriya", .dining),
                ("太興", .dining),
                // Convenience
                ("7-eleven", .convenience),
                ("7eleven", .convenience),
                ("circle k", .convenience),
                ("ok便利店", .convenience),
                // Groceries
                ("parknshop", .groceries),
                ("百佳", .groceries),
                ("fusion", .groceries),
                ("taste", .groceries),
                ("wellcome", .groceries),
                ("惠康", .groceries),
                ("market place", .groceries),
                ("donki", .groceries),
                ("don don donki", .groceries),
                ("aeon", .groceries),
                ("hktvmall", .groceries),
                ("759", .groceries),
                ("marks & spencer", .groceries),
                // Transport
                ("mtr", .transport),
                ("港鐵", .transport),
                ("kmb", .transport),
                ("九巴", .transport),
                ("citybus", .transport),
                ("城巴", .transport),
                ("uber", .transport),
                ("taxi", .transport),
                ("的士", .transport),
                // Octopus Top-Up (only match top-up / AAVS, not normal Octopus spending)
                ("add value", .octopusTopUp),
                ("top up", .octopusTopUp),
                ("top-up", .octopusTopUp),
                ("aavs", .octopusTopUp),
                ("增值", .octopusTopUp),
                // Shopping
                ("uniqlo", .shopping),
                ("zara", .shopping),
                ("apple store", .shopping),
                ("apple.com", .shopping),
                ("log-on", .shopping),
                ("sogo", .shopping),
                ("ikea", .shopping),
                ("宜家", .shopping),
                ("decathlon", .shopping),
                ("mannings", .shopping),
                ("萬寧", .shopping),
                ("watsons", .shopping),
                ("屈臣氏", .shopping),
                // Entertainment
                ("netflix", .entertainment),
                ("spotify", .entertainment),
                ("disney", .entertainment),
                ("cinema", .entertainment),
                ("戲院", .entertainment),
                ("mcl", .entertainment),
                ("emperor", .entertainment)
            ]
            for (keyword, category) in rules {
                context.insert(MerchantRule(keyword: keyword, category: category, isDefault: true))
            }
        }

        // 3. Seed Default Quick Templates (especially handy for 八達通)
        let templateDescriptor = FetchDescriptor<QuickTemplate>()
        if (try? context.fetchCount(templateDescriptor)) == 0 {
            let templates: [QuickTemplate] = [
                QuickTemplate(
                    titleZh: "八達通搭港鐵",
                    titleEn: "Octopus MTR",
                    amount: 12.5,
                    merchant: "MTR 港鐵",
                    category: .transport,
                    accountName: "八達通",
                    iconName: "tram.fill",
                    sortOrder: 0
                ),
                QuickTemplate(
                    titleZh: "八達通搭巴士",
                    titleEn: "Octopus Bus",
                    amount: 7.4,
                    merchant: "KMB 九巴",
                    category: .transport,
                    accountName: "八達通",
                    iconName: "bus.fill",
                    sortOrder: 1
                ),
                QuickTemplate(
                    titleZh: "便利店買嘢",
                    titleEn: "7-Eleven",
                    amount: 22,
                    merchant: "7-Eleven",
                    category: .convenience,
                    accountName: "八達通",
                    iconName: "storefront.fill",
                    sortOrder: 2
                ),
                QuickTemplate(
                    titleZh: "午餐",
                    titleEn: "Lunch",
                    amount: 65,
                    merchant: "茶餐廳",
                    category: .dining,
                    accountName: "八達通",
                    iconName: "fork.knife",
                    sortOrder: 3
                ),
                QuickTemplate(
                    titleZh: "買咖啡",
                    titleEn: "Coffee",
                    amount: 42,
                    merchant: "Starbucks",
                    category: .coffee,
                    accountName: "Visa",
                    iconName: "cup.and.saucer.fill",
                    sortOrder: 4
                )
            ]
            templates.forEach { context.insert($0) }
        }

        try? context.save()
    }

    // MARK: - Auto-Logging Engine (called by AppIntent & Simulator test)

    func autoLogWalletTransaction(
        rawAmount: String,
        merchant: String,
        cardName: String?,
        explicitCategory: SpendingCategory? = nil,
        source: TransactionSource = .appleWallet,
        currencyCode: String = "HKD",
        allowPendingZero: Bool = false
    ) -> TransactionRecord? {
        let parsed = Self.parseAmount(from: rawAmount)
        return autoLogWalletTransaction(
            numericAmount: parsed,
            merchant: merchant,
            cardName: cardName,
            explicitCategory: explicitCategory,
            source: source,
            currencyCode: currencyCode,
            allowPendingZero: allowPendingZero
        )
    }

    func autoLogWalletTransaction(
        numericAmount: Double?,
        merchant: String,
        cardName: String?,
        explicitCategory: SpendingCategory? = nil,
        source: TransactionSource = .appleWallet,
        currencyCode: String = "HKD",
        allowPendingZero: Bool = false
    ) -> TransactionRecord? {
        let finalAmount: Double
        let isPendingAmount: Bool

        if let numericAmount, numericAmount > 0 {
            finalAmount = numericAmount
            isPendingAmount = false
        } else if allowPendingZero {
            finalAmount = 0
            isPendingAmount = true
        } else {
            return nil
        }

        let context = container.mainContext
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCard = cardName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let matchedAccount: String
        if trimmedCard.isEmpty && isPendingAmount {
            // Hong Kong Octopus taps omit both Amount and Card in iOS Shortcuts
            matchedAccount = "八達通"
        } else {
            matchedAccount = matchAccount(for: cardName, in: context)
        }

        // Auto-discover & register any new Apple Pay / bank / e-wallet card on first use
        ensureAccountExists(named: matchedAccount, in: context, saveImmediately: false)

        let finalMerchant: String
        if !trimmedMerchant.isEmpty {
            finalMerchant = trimmedMerchant
        } else if matchedAccount.localizedCaseInsensitiveContains("八達通") || matchedAccount.localizedCaseInsensitiveContains("octopus") {
            finalMerchant = "八達通消費"
        } else {
            finalMerchant = "Apple Pay"
        }

        let matchedCategory = explicitCategory ?? categorize(merchant: finalMerchant, in: context)
        let finalCurrency = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "HKD" : currencyCode.uppercased()

        // Deduplicate if both Transaction & Notification automations fire for the same payment within 30s
        if !isPendingAmount && source == .appleWallet {
            let cutoff = Date.now.addingTimeInterval(-30)
            var recentDescriptor = FetchDescriptor<TransactionRecord>(
                sortBy: [SortDescriptor(\.date, order: .reverse)]
            )
            recentDescriptor.fetchLimit = 5
            if let recent = try? context.fetch(recentDescriptor),
               recent.contains(where: {
                   $0.date >= cutoff &&
                   abs($0.amount - finalAmount) < 0.001 &&
                   $0.accountName == matchedAccount &&
                   $0.source == .appleWallet
               }) {
                appendDebugLog("Duplicate skipped (<30s) | \(finalCurrency) \(String(format: "%.2f", finalAmount)) \(matchedAccount)")
                return nil
            }
        }

        var noteParts: [String] = []
        if let cardName, !cardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            noteParts.append("Apple Wallet · \(cardName)")
        }
        if isPendingAmount {
            noteParts.append("待補金額")
        }

        let record = TransactionRecord(
            amount: finalAmount,
            merchant: finalMerchant,
            note: noteParts.joined(separator: " · "),
            date: .now,
            category: matchedCategory,
            accountName: matchedAccount,
            source: source,
            currencyCode: finalCurrency
        )

        context.insert(record)
        do {
            try context.save()
        } catch {
            appendDebugLog("SwiftData save error: \(error.localizedDescription)")
            return nil
        }

        sendAutoLogNotification(record: record, isPendingAmount: isPendingAmount)
        return record
    }

    private static let genericNetworkKeywords: Set<String> = [
        "visa", "mastercard", "master", "amex", "american express", "ae", "unionpay", "銀聯"
    ]

    func matchAccount(for cardName: String?, in context: ModelContext) -> String {
        guard let cardName = cardName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cardName.isEmpty else {
            return "Visa"
        }

        let lower = cardName.lowercased()
        let descriptor = FetchDescriptor<PaymentAccount>(sortBy: [SortDescriptor(\.sortOrder)])
        guard let accounts = try? context.fetch(descriptor), !accounts.isEmpty else {
            return cardName
        }

        // 1. Exact case-insensitive account name match
        if let exact = accounts.first(where: { $0.name.lowercased() == lower }) {
            return exact.name
        }

        // 2. Score each account so bank-specific cards (e.g. "HSBC Visa" vs "Hang Seng Visa")
        //    always beat generic network catch-alls ("Visa") and never steal another bank's Visa.
        var bestAccount: PaymentAccount?
        var bestScore = 0

        for account in accounts {
            var score = 0
            let accNameLower = account.name.lowercased()

            if lower.contains(accNameLower) && !Self.genericNetworkKeywords.contains(accNameLower) {
                score += 500 + accNameLower.count
            }

            let keywords = account.keywordsList
            let specificKeywords = keywords.filter { !Self.genericNetworkKeywords.contains($0) }
            let networkKeywords = keywords.filter { Self.genericNetworkKeywords.contains($0) }

            for kw in specificKeywords where lower.contains(kw) {
                score += 100 + kw.count
            }

            // Only allow generic network fallback ("visa" / "mastercard" / "ae") if this account IS a generic
            // network bucket (account name itself is generic like "Visa", "Mastercard", "AE"), OR already matched its bank.
            let isGenericBucket = Self.genericNetworkKeywords.contains(accNameLower)
            if isGenericBucket || score > 0 {
                for kw in networkKeywords where lower.contains(kw) {
                    score += 10
                }
            }

            if score > bestScore {
                bestScore = score
                bestAccount = account
            }
        }

        if let bestAccount, bestScore > 0 {
            return bestAccount.name
        }
        return cardName
    }

    func categorize(merchant: String, in context: ModelContext) -> SpendingCategory {
        let lower = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return .other }

        let descriptor = FetchDescriptor<MerchantRule>()
        if let rules = try? context.fetch(descriptor) {
            // 1. Prefer custom/learned rules first (longest keyword wins), then default rules (longest keyword wins)
            let sortedRules = rules.sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault {
                    return !lhs.isDefault
                }
                return lhs.keyword.count > rhs.keyword.count
            }
            for rule in sortedRules {
                let key = rule.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !key.isEmpty && lower.contains(key) {
                    return rule.category
                }
            }
        }

        // 2. Fallback to built-in Hong Kong industry & brand keyword dictionary
        for (category, keywords) in Self.builtInIndustryRules {
            for keyword in keywords where lower.contains(keyword) {
                return category
            }
        }

        return .other
    }

    private static let nonLearnableMerchants: Set<String> = {
        var names: Set<String> = [
            "apple pay", "八達通消費", "octopus", "payme 消費", "alipayhk 消費", "八達通增值"
        ]
        for cat in SpendingCategory.allCases {
            names.insert(cat.displayName(isChinese: true).lowercased())
            names.insert(cat.displayName(isChinese: false).lowercased())
        }
        return names
    }()

    /// Learns a custom `MerchantRule` when the user manually sets or corrects a transaction's category.
    @discardableResult
    func learnCategory(merchant: String, category: SpendingCategory, in context: ModelContext) -> Bool {
        let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard !trimmed.isEmpty, !Self.nonLearnableMerchants.contains(lower) else {
            return false
        }

        let descriptor = FetchDescriptor<MerchantRule>()
        let rules = (try? context.fetch(descriptor)) ?? []

        // Update existing custom rule for the same merchant if present
        if let existingCustom = rules.first(where: { !$0.isDefault && $0.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lower }) {
            guard existingCustom.category != category else { return false }
            existingCustom.category = category
            try? context.save()
            return true
        }

        // Only insert a new learned rule if the current categorization doesn't already match
        let currentMatch = categorize(merchant: trimmed, in: context)
        guard currentMatch != category else { return false }
        // Don't create a new rule just to map to `.other` unless overriding an existing non-other auto-match
        if category == .other && currentMatch == .other {
            return false
        }

        context.insert(MerchantRule(keyword: trimmed, category: category, isDefault: false))
        try? context.save()
        return true
    }

    private static let builtInIndustryRules: [(SpendingCategory, [String])] = [
        (.coffee, [
            "pret a manger", "blue bottle", "cupping room", "flash coffee", "luckin", "瑞幸",
            "貢茶", "gong cha", "一芳", "迷客夏", "milksha", "吃茶三千", "茶百道", "霸王茶姬", "chagee",
            "comebuy", "coco都可", "賞茶", "茶飲", "手搖", "奶茶", "咖啡", "espresso", "roaster",
            "tea house", "bubble tea", "boba"
        ]),
        (.convenience, [
            "7-11", "7 11", "van go", "vango", "ok 便利店", "便利店", "convenience"
        ]),
        (.dining, [
            "譚仔三哥", "雲桂香", "南記", "敏華", "翠華", "翠河", "銀龍", "一粥麵", "美心mx",
            "元気", "元氣", "爭鮮", "牛角", "溫野菜", "敘福樓", "稻香", "添好運", "點點心",
            "shake shack", "five guys", "mos burger", "burger king", "pizza hut", "必勝客",
            "jollibee", "快樂蜂", "subway", "nando", "outback", "意粉屋", "spaghetti house",
            "pepper lunch", "yoshinoya", "sukiya", "すき家", "松屋", "丸龜", "marugame",
            "一蘭", "ichiran", "海底撈", "牛大人", "openrice", "ubereats",
            "茶餐廳", "餐廳", "冰室", "冰廳", "酒樓", "酒家", "海鮮", "火鍋", "打邊爐",
            "燒肉", "烤肉", "燒味", "點心", "飲茶", "拉麵", "烏冬", "車仔麵", "雲吞麵",
            "粉麵", "麵館", "麵家", "米線", "壽司", "刺身", "居酒屋", "食堂", "小廚", "小館",
            "私房菜", "甜品", "糖水", "雪糕", "蛋糕", "麵包", "餅店", "西餅", "烘焙",
            "restaurant", "bistro", "diner", "kitchen", "eatery", "noodle", "ramen",
            "sushi", "izakaya", "bbq", "hotpot", "dim sum", "bakery", "patisserie",
            "gelato", "dessert", "burger", "pizza", "steak", "grill", "food court", "canteen"
        ]),
        (.groceries, [
            "marketplace", "jasons", "citysuper", "city'super", "yata", "一田", "apita", "uny",
            "freshmart", "marks and spencer", "m&s food", "優品360", "best mart 360",
            "大生", "價真棧", "阿信屋", "建華", "街市", "pandamart",
            "超級市場", "超市", "食品", "糧油", "凍肉", "水果", "生果", "鮮果",
            "supermarket", "grocery", "groceries", "fresh market"
        ]),
        (.transport, [
            "龍運", "新巴", "電車", "tramways", "天星小輪", "star ferry", "渡輪", "ferry",
            "小巴", "minibus", "hk taxi", "didi", "高德", "機場快綫", "airport express",
            "高鐵", "易通行", "hketoll", "快易通", "autotoll",
            "shell", "esso", "caltex", "加德士", "sinopec", "中石化", "petrochina", "中石油",
            "tesla supercharger", "停車場", "泊車", "隧道", "油站", "入油", "車費",
            "機票", "航空", "國泰", "cathay", "hk express", "快運",
            "parking", "carpark", "car park", "tunnel", "toll", "petrol", "gas station",
            "airlines", "airways"
        ]),
        (.health, [
            "龍豐", "lung fung", "華潤堂", "位元堂", "余仁生", "同仁堂", "卓健", "quality healthcare",
            "盈健", "human health", "養和", "聖德肋撒", "仁安", "浸會醫院", "港怡", "明德",
            "藥房", "藥行", "西藥", "中醫", "診所", "醫務所", "醫務中心", "醫院",
            "牙醫", "牙科", "眼科", "物理治療", "體檢", "保健", "眼鏡",
            "clinic", "medical", "hospital", "dental", "dentist", "pharmacy",
            "dispensary", "doctor", "physio", "optical"
        ]),
        (.entertainment, [
            "英皇戲院", "百老匯院線", "百老匯電影", "嘉禾", "golden harvest", "cinema city",
            "youtube", "apple tv", "apple music", "kkbox", "moov", "now tv", "viu",
            "playstation", "psn", "nintendo", "steam", "xbox",
            "海洋公園", "ocean park", "迪士尼", "disneyland", "klook", "kkday",
            "trip.com", "agoda", "booking.com", "airbnb", "cityline", "urbtix", "城市售票網", "快達票",
            "電影", "影院", "門票", "演唱會", "卡拉ok", "唱k", "桌遊", "密室", "遊樂場",
            "健身", "pure fitness", "24/7 fitness", "anytime fitness", "gym", "fitness",
            "movie", "theatre", "theater", "ticket", "concert", "karaoke", "bowling",
            "arcade", "gaming", "酒店", "hotel"
        ]),
        (.bills, [
            "中電", "clp", "港燈", "hk electric", "煤氣", "towngas", "水務署", "差餉", "稅務局",
            "csl", "1010", "smartone", "數碼通", "3hk", "中國移動", "cmhk", "sosim", "club sim",
            "hkbn", "香港寬頻", "netvigator", "網上行", "pccw", "電訊盈科",
            "icloud", "google one", "chatgpt", "openai", "claude", "anthropic", "cursor",
            "github", "dropbox", "microsoft 365", "adobe",
            "aia", "友邦", "prudential", "保誠", "manulife", "宏利", "fwd", "富衛",
            "bupa", "保柏", "bowtie", "保泰", "axa", "安盛", "zurich", "蘇黎世",
            "管理費", "電費", "水費", "煤氣費", "寬頻", "電話費", "月費", "保險", "保費",
            "租金", "交租", "學費", "捐款",
            "utility", "telecom", "broadband", "mobile plan", "insurance",
            "subscription", "membership", "tuition", "rent"
        ]),
        (.shopping, [
            "muji", "無印", "實惠", "pricerite", "日本城", "jhc", "豐澤", "fortress",
            "百老滙", "百老匯", "broadway", "衛訊", "wilson", "蘇寧", "suning",
            "誠品", "eslite", "商務印書館", "三聯書店", "中華書局", "sasa", "莎莎", "sephora",
            "nike", "adidas", "new balance", "lululemon", "h&m",
            "淘寶", "taobao", "tmall", "天貓", "jd.com", "京東", "amazon", "pinduoduo", "拼多多",
            "zalora", "farfetch", "ssense", "carousell", "app store", "itunes",
            "百貨", "書店", "電器", "數碼", "服裝", "時裝", "波鞋", "鞋店", "精品",
            "文具", "家居", "傢俬", "化妝品", "護膚", "珠寶", "鐘錶",
            "department store", "bookstore", "electronics", "boutique", "fashion",
            "apparel", "cosmetics", "jewelry"
        ])
    ]

    static func parseAmount(from input: String) -> Double? {
        let cleaned = input
            .replacingOccurrences(of: "HK$", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "HKD", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Double(cleaned) {
            return abs(direct)
        }
        // Fallback regex to extract first decimal number
        let pattern = #"[0-9]+(\.[0-9]+)?"#
        if let range = cleaned.range(of: pattern, options: .regularExpression) {
            return Double(cleaned[range])
        }
        return nil
    }

    // MARK: - Local Notifications

    func requestNotificationPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func sendAutoLogNotification(record: TransactionRecord, isPendingAmount: Bool = false) {
        let notificationsEnabled = UserDefaults.standard.object(forKey: "tapbook_notifications") as? Bool ?? true
        guard notificationsEnabled else { return }

        let savedLang = UserDefaults.standard.string(forKey: "tapbook_language") ?? AppLanguage.zhHK.rawValue
        let isChinese = savedLang == AppLanguage.zhHK.rawValue ||
            (savedLang == AppLanguage.system.rawValue && (Locale.preferredLanguages.first?.hasPrefix("zh") ?? true))

        let content = UNMutableNotificationContent()
        if isPendingAmount {
            if isChinese {
                content.title = "TapBook 偵測到拍卡（待補金額）"
                content.body = "\(record.merchant)（\(record.accountName)）未回傳金額，點此打開補填。"
            } else {
                content.title = "TapBook Tap Detected (Needs Amount)"
                content.body = "\(record.merchant) (\(record.accountName)) had no amount. Tap to fill in."
            }
        } else {
            let symbol = record.currencyCode == "HKD" ? "HK$" : "\(record.currencyCode) "
            let formattedAmount = String(format: "\(symbol)%.2f", record.amount)
            if isChinese {
                content.title = "TapBook 已自動記帳"
                content.body = "\(record.merchant) · \(formattedAmount)（\(record.category.displayName(isChinese: true)) · \(record.accountName)）"
            } else {
                content.title = "TapBook Auto-Logged"
                content.body = "\(record.merchant) · \(formattedAmount) (\(record.category.displayName(isChinese: false)) · \(record.accountName))"
            }
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "tapbook-autolog-\(record.id.uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - CSV Export

    static func generateCSV(from records: [TransactionRecord], isChinese: Bool) -> String {
        let header = isChinese
            ? "日期,時間,商戶,金額,貨幣,分類,帳戶,來源,備註"
            : "Date,Time,Merchant,Amount,Currency,Category,Account,Source,Note"
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        var rows = [header]
        for r in records {
            let d = dateFormatter.string(from: r.date)
            let t = timeFormatter.string(from: r.date)
            let merchant = escapeCSV(r.merchant)
            let amount = String(format: "%.2f", r.amount)
            let currency = escapeCSV(r.currencyCode)
            let category = escapeCSV(r.category.displayName(isChinese: isChinese))
            let account = escapeCSV(r.accountName)
            let source = escapeCSV(r.source.badgeLabel(isChinese: isChinese))
            let note = escapeCSV(r.note)
            rows.append("\(d),\(t),\(merchant),\(amount),\(currency),\(category),\(account),\(source),\(note)")
        }
        return rows.joined(separator: "\n")
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
