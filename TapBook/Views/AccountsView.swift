import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct AccountsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var transactions: [TransactionRecord]

    @Query(sort: \QuickTemplate.sortOrder)
    private var templates: [QuickTemplate]

    @State private var showingAddAccount = false
    @State private var editingAccount: PaymentAccount?
    @State private var showingAddTemplate = false
    @State private var editingTemplate: QuickTemplate?

    private func monthlySpending(for accountName: String) -> Double {
        let cal = Calendar.current
        let now = Date.now
        return transactions
            .filter { $0.accountName == accountName && cal.isDate($0.date, equalTo: now, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }
    }

    private var unusedAccountCount: Int {
        let usedNames = Set(transactions.map(\.accountName))
        return accounts.filter { $0.type != .cash && !usedNames.contains($0.name) }.count
    }

    private func removeUnusedAccounts() {
        let usedNames = Set(transactions.map(\.accountName))
        for account in accounts where account.type != .cash && !usedNames.contains(account.name) {
            modelContext.delete(account)
        }
        try? modelContext.save()
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(accounts) { account in
                        AccountCardRow(
                            account: account,
                            monthlySpent: monthlySpending(for: account.name)
                        )
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .onTapGesture {
                            editingAccount = account
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            modelContext.delete(accounts[index])
                        }
                        try? modelContext.save()
                    }
                } header: {
                    Text(lang.t("你的卡片與電子錢包（自動感應新增）", "Your Cards & Wallets (Auto-Discovered)"))
                } footer: {
                    Text(lang.t(
                        "每當你用新嘅 Apple Pay 信用卡、八達通、PayMe 或 AlipayHK 付款，系統就會自動將該卡加到此列表（iOS 不允許直接掃描未用過嘅 Wallet 卡片）。你亦可左掃刪除未用嘅卡片，或按右上角 ＋ 手動新增。",
                        "Whenever you pay with a new Apple Pay card, Octopus, PayMe, or AlipayHK, TapBook automatically adds it here (iOS does not allow scanning unused Wallet cards). Swipe left to remove unused cards, or tap + to add manually."
                    ))
                }

                Section {
                    ForEach(templates) { template in
                        HStack(spacing: 12) {
                            SolidIconBadge(
                                systemName: template.iconName,
                                color: template.category.color,
                                size: 36,
                                cornerRadius: 10,
                                font: .subheadline.weight(.bold)
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.title(isChinese: lang.isChinese))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                Text("\(template.merchant) · \(template.accountName)")
                                    .font(.caption)
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                            }
                            Spacer()
                            Text(lang.formatCurrency(template.amount))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(TapBookTheme.primaryInk)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editingTemplate = template
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            modelContext.delete(templates[index])
                        }
                        try? modelContext.save()
                    }

                    Button {
                        showingAddTemplate = true
                    } label: {
                        Label(lang.t("新增一鍵快記模板", "Add Quick Tap Template"), systemImage: "plus.circle.fill")
                            .fontWeight(.semibold)
                            .foregroundStyle(TapBookTheme.cobalt)
                    }
                } header: {
                    Text(lang.t("八達通／常用一鍵快記模板", "Octopus & Quick Tap Templates"))
                }
            }
            .scrollContentBackground(.hidden)
            .background(TapBookTheme.canvasBackground)
            .navigationTitle(lang.t("帳戶與卡片", "Accounts"))
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if unusedAccountCount > 0 {
                        Menu {
                            Button(role: .destructive) {
                                removeUnusedAccounts()
                            } label: {
                                Label(
                                    lang.t("清理 \(unusedAccountCount) 張無交易紀錄的卡片", "Remove \(unusedAccountCount) Unused Cards"),
                                    systemImage: "sparkles"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }

                    Button {
                        showingAddAccount = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddAccount) {
                AccountEditorSheet(account: nil, nextSortOrder: accounts.count)
            }
            .sheet(item: $editingAccount) { account in
                AccountEditorSheet(account: account, nextSortOrder: account.sortOrder)
            }
            .sheet(isPresented: $showingAddTemplate) {
                QuickTemplateEditorSheet(template: nil, nextSortOrder: templates.count)
            }
            .sheet(item: $editingTemplate) { template in
                QuickTemplateEditorSheet(template: template, nextSortOrder: template.sortOrder)
            }
        }
    }
}

struct CardGradientSurface: View {
    let colors: [Color]
    var cornerRadius: CGFloat = 20

    var body: some View {
        let resolved = colors.isEmpty ? [Color(hex: "#1E3A8A"), Color(hex: "#2563EB")] : colors
        ZStack {
            LinearGradient(
                colors: resolved,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Subtle Apple Wallet specular highlight
            RadialGradient(
                colors: [.white.opacity(0.22), .clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: 210
            )
            // Gentle bottom-left depth vignette so typography stays sharp
            LinearGradient(
                colors: [.clear, .black.opacity(0.16)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(.white.opacity(0.22), lineWidth: 1)
        )
    }
}

struct AccountCardRow: View {
    @Environment(LanguageStore.self) private var lang
    let account: PaymentAccount
    let monthlySpent: Double

    var body: some View {
        let colors = TapBookTheme.accountGradient(for: account)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: account.iconName)
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Text(account.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)

                Spacer()

                Text(account.type.displayName(isChinese: lang.isChinese))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.22), in: Capsule())
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang.t("今月支出", "This Month"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.86))
                    Text(lang.formatCurrency(monthlySpent))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                }
                Spacer()
                if !account.walletMatchKeywords.isEmpty {
                    Text(lang.t("關鍵字：\(account.walletMatchKeywords)", "Match: \(account.walletMatchKeywords)"))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .frame(maxWidth: 165, alignment: .trailing)
                }
            }
        }
        .padding(18)
        .background(CardGradientSurface(colors: colors, cornerRadius: 20))
        .shadow(color: (colors.first ?? Color(hex: account.colorHex)).opacity(0.32), radius: 10, y: 5)
    }
}

struct AccountEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    let account: PaymentAccount?
    let nextSortOrder: Int

    @State private var name: String = ""
    @State private var type: AccountType = .creditCard
    @State private var keywords: String = ""
    @State private var colorHex: String = "#0F172A,#1D4ED8,#0284C7"
    @State private var startColor: Color = Color(hex: "#0F172A")
    @State private var endColor: Color = Color(hex: "#0284C7")
    @State private var isSyncingPickers = false
    @State private var hasCustomColor = false
    @State private var showingRenameConfirm = false
    @State private var affectedCount: Int = 0

    @State private var selectedArtworkItem: PhotosPickerItem?
    @State private var isExtractingColors = false
    @State private var extractStatusMessage: String?

    private var previewColors: [Color] {
        TapBookTheme.gradientColors(fromHexString: colorHex)
    }

    private var currentHexStops: [String] {
        TapBookTheme.parseHexStops(colorHex)
    }

    var body: some View {
        NavigationStack {
            Form {
                // Live Apple Pay Card Gradient Preview
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: type.defaultIcon)
                                .font(.body.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? lang.t("你的卡片名稱", "Your Card Name")
                                 : name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Spacer()

                            Text(type.displayName(isChinese: lang.isChinese))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(.white.opacity(0.22), in: Capsule())
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("真實卡面漸變預覽", "Live Card Gradient Preview"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.84))
                                Text("HK$1,280.00")
                                    .font(.title3.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            HStack(spacing: 5) {
                                ForEach(Array(previewColors.enumerated()), id: \.offset) { _, stopColor in
                                    Circle()
                                        .fill(stopColor)
                                        .frame(width: 14, height: 14)
                                        .overlay(Circle().stroke(.white.opacity(0.75), lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(18)
                    .background(CardGradientSurface(colors: previewColors, cornerRadius: 20))
                    .shadow(color: (previewColors.first ?? .blue).opacity(0.28), radius: 8, y: 4)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                // Extract Gradient from Real Apple Pay Screenshot
                Section {
                    PhotosPicker(selection: $selectedArtworkItem, matching: .images) {
                        HStack(spacing: 10) {
                            Image(systemName: "eyedropper.halffull")
                                .font(.body.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(
                                    LinearGradient(
                                        colors: [TapBookTheme.cobalt, Color(hex: "#7C3AED")],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("從 Apple Pay 截圖／卡面相片吸色", "Match Colors from Apple Pay Screenshot"))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(TapBookTheme.primaryInk)
                                Text(lang.t("本機自動擷取卡面主色與副色，產生真實漸變", "Extracts dominant card tones on-device into a gradient"))
                                    .font(.caption)
                                    .foregroundStyle(TapBookTheme.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TapBookTheme.secondaryInk)
                        }
                        .padding(.vertical, 4)
                    }

                    if isExtractingColors {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(lang.t("正在分析卡面真實色彩...", "Analyzing card artwork colors..."))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(TapBookTheme.secondaryInk)
                        }
                    } else if let extractStatusMessage {
                        Label(extractStatusMessage, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(TapBookTheme.emerald)
                    }
                } header: {
                    Text(lang.t("真實 Apple Pay 卡面吸色", "Real Card Color Extraction"))
                }

                // Hong Kong Real Card Skins Carousel
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(TapBookTheme.hkCardSkins) { skin in
                                let isSelected = colorHex.lowercased() == skin.storageString.lowercased()
                                Button {
                                    applySkin(skin)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topTrailing) {
                                            CardGradientSurface(colors: skin.colors, cornerRadius: 11)
                                                .frame(width: 86, height: 52)
                                            if isSelected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.white)
                                                    .padding(5)
                                            }
                                        }
                                        Text(skin.displayName(isChinese: lang.isChinese))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(TapBookTheme.primaryInk)
                                            .lineLimit(1)
                                            .frame(width: 86, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))

                    ColorPicker(lang.t("漸變起點色（左上）", "Gradient Start (Top-Left)"), selection: $startColor, supportsOpacity: false)
                        .onChange(of: startColor) { _, _ in
                            syncCustomTwoStopGradient()
                        }

                    ColorPicker(lang.t("漸變終點色（右下）", "Gradient End (Bottom-Right)"), selection: $endColor, supportsOpacity: false)
                        .onChange(of: endColor) { _, _ in
                            syncCustomTwoStopGradient()
                        }
                } header: {
                    Text(lang.t("香港真實卡面漸變庫與微調", "HK Card Skins & Gradient Customizer"))
                }

                Section(lang.t("基本資料", "Account Info")) {
                    TextField(lang.t("帳戶名稱（例如：HSBC Red、AE Explorer）", "Name (e.g. HSBC Red, AE Explorer)"), text: $name)
                        .onChange(of: name) { _, newName in
                            if !hasCustomColor, let skin = TapBookTheme.matchingHKCardSkin(for: newName, keywords: keywords) {
                                colorHex = skin.storageString
                                syncPickersFromColorHex()
                            }
                        }
                    Picker(lang.t("類型", "Type"), selection: $type) {
                        ForEach(AccountType.allCases) { item in
                            Text(item.displayName(isChinese: lang.isChinese)).tag(item)
                        }
                    }
                }

                Section {
                    TextField(lang.t("以逗號分隔，例如：visa, hsbc, red", "Comma-separated, e.g. visa, hsbc"), text: $keywords)
                } header: {
                    Text(lang.t("Apple Wallet 配對關鍵字", "Apple Wallet Match Keywords"))
                } footer: {
                    Text(lang.t(
                        "當 Apple Wallet 傳入嘅卡名包含呢啲字眼時，就會自動歸入此帳戶。",
                        "Incoming Apple Wallet card names containing these keywords will automatically match this account."
                    ))
                }
            }
            .navigationTitle(account == nil ? lang.t("新增帳戶", "Add Account") : lang.t("編輯帳戶", "Edit Account"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t("儲存", "Save")) { handleSaveTapped() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog(
                lang.t(
                    "過往有 \(affectedCount) 筆「\(account?.name ?? "")」紀錄，要一齊改名嗎？",
                    "Found \(affectedCount) existing records under '\(account?.name ?? "")'. Update them too?"
                ),
                isPresented: $showingRenameConfirm,
                titleVisibility: .visible
            ) {
                Button(lang.t("一齊改名為「\(name.trimmingCharacters(in: .whitespacesAndNewlines))」", "Rename all to '\(name.trimmingCharacters(in: .whitespacesAndNewlines))'")) {
                    commitSave(cascadeRename: true)
                }
                Button(lang.t("只改帳戶名，舊紀錄保留原名", "Rename account only, keep past records")) {
                    commitSave(cascadeRename: false)
                }
                Button(lang.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(lang.t(
                    "如果你有多張同類卡（例如多張唔同銀行 Visa），建議揀「只改帳戶名」，避免將其他銀行嘅舊紀錄一齊改錯。",
                    "If you have multiple cards (e.g. multiple Visa cards), choose 'Rename account only' so other cards' past records stay untouched."
                ))
            }
            .onAppear {
                if let account {
                    name = account.name
                    type = account.type
                    keywords = account.walletMatchKeywords
                    let stops = TapBookTheme.parseHexStops(account.colorHex)
                    if stops.count >= 2 {
                        colorHex = account.colorHex
                        hasCustomColor = true
                    } else if let skin = TapBookTheme.matchingHKCardSkin(for: account.name, keywords: account.walletMatchKeywords) {
                        colorHex = skin.storageString
                    } else {
                        colorHex = account.colorHex
                    }
                    syncPickersFromColorHex()
                } else {
                    syncPickersFromColorHex()
                }
            }
            .onChange(of: selectedArtworkItem) { _, newItem in
                guard let newItem else { return }
                isExtractingColors = true
                extractStatusMessage = nil
                Task {
                    defer {
                        Task { @MainActor in
                            isExtractingColors = false
                            selectedArtworkItem = nil
                        }
                    }
                    guard let data = try? await newItem.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        return
                    }
                    let extracted = await CardArtworkColorExtractor.extractGradient(from: image)
                    await MainActor.run {
                        colorHex = extracted.storageString
                        hasCustomColor = true
                        syncPickersFromColorHex()
                        let count = extracted.hexStops.count
                        extractStatusMessage = extracted.detectedCardRect
                            ? lang.t("已自動框選卡面並擷取 \(count) 個真實漸變色！", "Card detected — extracted \(count) authentic gradient tones!")
                            : lang.t("已從截圖擷取 \(count) 個漸變色！", "Extracted \(count) gradient tones from screenshot!")
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
        }
    }

    private func applySkin(_ skin: HKCardSkin) {
        colorHex = skin.storageString
        hasCustomColor = true
        extractStatusMessage = nil
        syncPickersFromColorHex()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func syncPickersFromColorHex() {
        isSyncingPickers = true
        let colors = TapBookTheme.gradientColors(fromHexString: colorHex)
        if let first = colors.first {
            startColor = first
        }
        if let last = colors.last {
            endColor = last
        }
        DispatchQueue.main.async {
            isSyncingPickers = false
        }
    }

    private func syncCustomTwoStopGradient() {
        guard !isSyncingPickers else { return }
        let startHex = startColor.toHexString()
        let endHex = endColor.toHexString()
        let stops = TapBookTheme.parseHexStops(colorHex)
        let currentStart = stops.first?.uppercased()
        let currentEnd = stops.last?.uppercased()
        if startHex.uppercased() != currentStart || endHex.uppercased() != currentEnd {
            colorHex = "\(startHex),\(endHex)"
            hasCustomColor = true
        }
    }

    private func handleSaveTapped() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let account, account.name != trimmed {
            let oldName = account.name
            let txCount = (try? modelContext.fetch(FetchDescriptor<TransactionRecord>()))?
                .filter { $0.accountName == oldName }.count ?? 0
            if txCount > 0 {
                affectedCount = txCount
                showingRenameConfirm = true
                return
            }
        }
        commitSave(cascadeRename: true)
    }

    private func commitSave(cascadeRename: Bool) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let account {
            let oldName = account.name
            account.name = trimmed
            account.type = type
            account.walletMatchKeywords = keywords
            account.colorHex = colorHex
            account.iconName = type.defaultIcon

            if cascadeRename && oldName != trimmed {
                if let records = try? modelContext.fetch(FetchDescriptor<TransactionRecord>()) {
                    for record in records where record.accountName == oldName {
                        record.accountName = trimmed
                    }
                }
                if let templates = try? modelContext.fetch(FetchDescriptor<QuickTemplate>()) {
                    for template in templates where template.accountName == oldName {
                        template.accountName = trimmed
                    }
                }
            }
        } else {
            let newAccount = PaymentAccount(
                name: trimmed,
                walletMatchKeywords: keywords,
                type: type,
                colorHex: colorHex,
                iconName: type.defaultIcon,
                sortOrder: nextSortOrder
            )
            modelContext.insert(newAccount)
        }
        try? modelContext.save()
        dismiss()
    }
}

struct QuickTemplateEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LanguageStore.self) private var lang

    @Query(sort: \PaymentAccount.sortOrder)
    private var accounts: [PaymentAccount]

    let template: QuickTemplate?
    let nextSortOrder: Int

    @State private var title: String = ""
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var category: SpendingCategory = .transport
    @State private var accountName: String = "八達通"

    private var parsedAmount: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(lang.t("按鈕名稱（例如：搭小巴）", "Button Title (e.g. Minibus)"), text: $title)
                TextField(lang.t("商戶名稱（例如：綠色專線小巴）", "Merchant (e.g. Green Minibus)"), text: $merchant)
                HStack {
                    Text("HK$")
                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                }
                Picker(lang.t("分類", "Category"), selection: $category) {
                    ForEach(SpendingCategory.allCases) { cat in
                        Label(cat.displayName(isChinese: lang.isChinese), systemImage: cat.icon).tag(cat)
                    }
                }
                Picker(lang.t("帳戶", "Account"), selection: $accountName) {
                    ForEach(accounts) { acc in
                        Text(acc.name).tag(acc.name)
                    }
                    if !accountName.isEmpty && !accounts.contains(where: { $0.name == accountName }) {
                        Text(accountName).tag(accountName)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(template == nil ? lang.t("新增快記模板", "New Quick Template") : lang.t("編輯快記模板", "Edit Quick Template"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t("儲存", "Save")) {
                        guard let amount = parsedAmount, amount > 0 else { return }
                        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? finalTitle : merchant.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let template {
                            template.titleZh = finalTitle
                            template.titleEn = finalTitle
                            template.amount = amount
                            template.merchant = finalMerchant
                            template.category = category
                            template.accountName = accountName
                            template.iconName = category.icon
                        } else {
                            let newTemplate = QuickTemplate(
                                titleZh: finalTitle,
                                titleEn: finalTitle,
                                amount: amount,
                                merchant: finalMerchant,
                                category: category,
                                accountName: accountName,
                                iconName: category.icon,
                                sortOrder: nextSortOrder
                            )
                            modelContext.insert(newTemplate)
                        }
                        try? modelContext.save()
                        dismiss()
                    }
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
                if let template {
                    title = template.title(isChinese: lang.isChinese)
                    amountText = String(format: "%.2f", template.amount)
                    merchant = template.merchant
                    category = template.category
                    accountName = template.accountName
                }
            }
        }
    }
}
