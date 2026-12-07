import SwiftUI
import UIKit

struct HKCardSkin: Identifiable, Hashable {
    let id: String
    let nameZh: String
    let nameEn: String
    let matchKeywords: [String]
    let hexStops: [String]

    var storageString: String {
        hexStops.joined(separator: ",")
    }

    var colors: [Color] {
        hexStops.map { Color(hex: $0) }
    }

    var primaryHex: String {
        hexStops.count >= 2 ? hexStops[1] : (hexStops.first ?? "#1D4ED8")
    }

    func displayName(isChinese: Bool) -> String {
        isChinese ? nameZh : nameEn
    }
}

enum TapBookTheme {
    static let canvasBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.043, green: 0.067, blue: 0.125, alpha: 1) // #0B1120
            : UIColor(red: 0.914, green: 0.933, blue: 0.961, alpha: 1) // #E9EEF5
    })

    static let cardSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.082, green: 0.118, blue: 0.196, alpha: 1) // #151E32
            : UIColor.white
    })

    static let cardBorder = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 0.85) // #CBD5E1
    })

    static let primaryInk = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1) // #F8FAFC
            : UIColor(red: 0.059, green: 0.090, blue: 0.165, alpha: 1) // #0F172A
    })

    static let secondaryInk = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.580, green: 0.639, blue: 0.722, alpha: 1) // #94A3B8
            : UIColor(red: 0.278, green: 0.333, blue: 0.412, alpha: 1) // #475569
    })

    static let midnightNavy = Color(hex: "#0F172A")
    static let cobalt = Color(hex: "#1D4ED8")
    static let oceanCyan = Color(hex: "#0284C7")
    static let emerald = Color(hex: "#10B981")
    static let brightEmerald = Color(hex: "#34D399")
    static let amber = Color(hex: "#F59E0B")
    static let rose = Color(hex: "#E11D48")
    static let tangerine = Color(hex: "#EA580C")

    // MARK: - Hong Kong Real Apple Pay Card Skin Gradient Library
    // Ordered most-specific first so e.g. "HSBC Visa Signature" matches before generic "HSBC".

    static let hkCardSkins: [HKCardSkin] = [
        HKCardSkin(
            id: "hsbc_red",
            nameZh: "HSBC Red",
            nameEn: "HSBC Red",
            matchKeywords: ["hsbc red", "red card", "red 信用卡"],
            hexStops: ["#7F1D1D", "#DC2626", "#991B1B"]
        ),
        HKCardSkin(
            id: "hsbc_vs",
            nameZh: "HSBC Visa Signature",
            nameEn: "HSBC Visa Signature",
            matchKeywords: ["visa signature", "hsbc signature", "hsbc vs"],
            hexStops: ["#09090B", "#27272A", "#85662B"]
        ),
        HKCardSkin(
            id: "hsbc_everymile",
            nameZh: "HSBC EveryMile",
            nameEn: "HSBC EveryMile",
            matchKeywords: ["everymile", "every mile"],
            hexStops: ["#0F172A", "#0E4D64", "#1D7874"]
        ),
        HKCardSkin(
            id: "hsbc_premier",
            nameZh: "HSBC Premier / Pulse",
            nameEn: "HSBC Premier / Pulse",
            matchKeywords: ["hsbc premier", "hsbc pulse", "premier", "pulse"],
            hexStops: ["#111827", "#374151", "#B91C1C"]
        ),
        HKCardSkin(
            id: "hsbc_classic",
            nameZh: "HSBC 滙豐",
            nameEn: "HSBC Classic",
            matchKeywords: ["hsbc", "滙豐", "匯豐"],
            hexStops: ["#881337", "#DC2626", "#1F2937"]
        ),
        HKCardSkin(
            id: "ae_explorer",
            nameZh: "AE Explorer",
            nameEn: "AE Explorer",
            matchKeywords: ["explorer"],
            hexStops: ["#0B1F3A", "#0E4D7B", "#1B9AAA"]
        ),
        HKCardSkin(
            id: "ae_platinum",
            nameZh: "AE Platinum 白金",
            nameEn: "AE Platinum",
            matchKeywords: ["platinum", "白金"],
            hexStops: ["#334155", "#64748B", "#475569"]
        ),
        HKCardSkin(
            id: "ae_blue",
            nameZh: "AE / Blue Cash",
            nameEn: "Amex Blue",
            matchKeywords: ["american express", "amex", "blue cash", "美國運通", "ae"],
            hexStops: ["#075985", "#0284C7", "#38BDF8"]
        ),
        HKCardSkin(
            id: "mox",
            nameZh: "Mox Card",
            nameEn: "Mox Card",
            matchKeywords: ["mox"],
            hexStops: ["#0F4C5C", "#0D9488", "#06B6D4"]
        ),
        HKCardSkin(
            id: "hangseng_mmpower",
            nameZh: "恒生 MMPOWER",
            nameEn: "Hang Seng MMPOWER",
            matchKeywords: ["mmpower"],
            hexStops: ["#111827", "#4C1D95", "#9333EA"]
        ),
        HKCardSkin(
            id: "hangseng_enjoy",
            nameZh: "恒生 enJoy / 恒生",
            nameEn: "Hang Seng",
            matchKeywords: ["hang seng", "恒生", "enjoy"],
            hexStops: ["#064E3B", "#059669", "#10B981"]
        ),
        HKCardSkin(
            id: "scb_cathay",
            nameZh: "渣打國泰 Cathay",
            nameEn: "SCB Cathay",
            matchKeywords: ["cathay", "國泰"],
            hexStops: ["#064E3B", "#0F766E", "#A16207"]
        ),
        HKCardSkin(
            id: "scb_simplycash",
            nameZh: "渣打 Simply Cash",
            nameEn: "SCB Simply Cash",
            matchKeywords: ["standard chartered", "simply cash", "scb", "渣打"],
            hexStops: ["#0F172A", "#0F766E", "#0284C7"]
        ),
        HKCardSkin(
            id: "dbs_black",
            nameZh: "DBS Black / 星展",
            nameEn: "DBS Black",
            matchKeywords: ["dbs", "星展", "eminent"],
            hexStops: ["#111827", "#27272A", "#B91C1C"]
        ),
        HKCardSkin(
            id: "citi",
            nameZh: "Citi 花旗",
            nameEn: "Citi",
            matchKeywords: ["citi", "citibank", "花旗"],
            hexStops: ["#0F172A", "#1D4ED8", "#0EA5E9"]
        ),
        HKCardSkin(
            id: "bochk",
            nameZh: "中銀 BOCHK / Chill",
            nameEn: "BOCHK / Chill",
            matchKeywords: ["bochk", "中銀", "chill"],
            hexStops: ["#450A0A", "#991B1B", "#B45309"]
        ),
        HKCardSkin(
            id: "za",
            nameZh: "ZA Card",
            nameEn: "ZA Card",
            matchKeywords: ["za card", "za bank", "眾安"],
            hexStops: ["#065F46", "#16A34A", "#22C55E"]
        ),
        HKCardSkin(
            id: "octopus",
            nameZh: "八達通 Octopus",
            nameEn: "Octopus",
            matchKeywords: ["八達通", "octopus"],
            hexStops: ["#C2410C", "#EA580C", "#F59E0B"]
        ),
        HKCardSkin(
            id: "payme",
            nameZh: "PayMe",
            nameEn: "PayMe",
            matchKeywords: ["payme"],
            hexStops: ["#881337", "#E11D48", "#F43F5E"]
        ),
        HKCardSkin(
            id: "alipayhk",
            nameZh: "AlipayHK",
            nameEn: "AlipayHK",
            matchKeywords: ["alipay", "支付寶"],
            hexStops: ["#1E40AF", "#0284C7", "#0EA5E9"]
        ),
        HKCardSkin(
            id: "paypal",
            nameZh: "PayPal",
            nameEn: "PayPal",
            matchKeywords: ["paypal"],
            hexStops: ["#1E3A8A", "#1D4ED8", "#0284C7"]
        ),
        HKCardSkin(
            id: "cash",
            nameZh: "現金 Cash",
            nameEn: "Cash",
            matchKeywords: ["現金", "cash"],
            hexStops: ["#065F46", "#059669", "#10B981"]
        )
    ]

    static func matchingHKCardSkin(for name: String, keywords: String = "") -> HKCardSkin? {
        let combined = "\(name) \(keywords)".lowercased()
        let tokens = combined
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        for skin in hkCardSkins {
            for kw in skin.matchKeywords {
                if kw.count <= 2 {
                    if tokens.contains(kw) || name.lowercased().trimmingCharacters(in: .whitespaces) == kw {
                        return skin
                    }
                } else if combined.contains(kw) {
                    return skin
                }
            }
        }
        return nil
    }

    // MARK: - Gradient & Color Resolution

    /// Parses a stored `colorHex` string (single "#RRGGBB" or comma-separated "#A,#B,#C").
    static func parseHexStops(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func gradientColors(fromHexString raw: String) -> [Color] {
        let stops = parseHexStops(raw)
        if stops.count >= 2 {
            return stops.map { Color(hex: $0) }
        }
        if let single = stops.first {
            return synthesizedGradient(fromHex: single)
        }
        return [Color(hex: "#1E3A8A"), Color(hex: "#2563EB"), Color(hex: "#0284C7")]
    }

    /// Synthesizes a rich 3-stop card gradient from a single base hex color.
    static func synthesizedGradient(fromHex hex: String) -> [Color] {
        let base = UIColor(Color(hex: hex))
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard base.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            let color = Color(hex: hex)
            return [color, color.opacity(0.84)]
        }
        let start = Color(UIColor(
            hue: max(0, h - 0.025),
            saturation: min(1, s * 1.08),
            brightness: max(0.14, b * 0.68),
            alpha: 1
        ))
        let mid = Color(UIColor(hue: h, saturation: s, brightness: min(0.78, b), alpha: 1))
        let end = Color(UIColor(
            hue: (h + 0.035).truncatingRemainder(dividingBy: 1.0),
            saturation: max(0.15, s * 0.92),
            brightness: min(0.86, b * 1.18 + 0.05),
            alpha: 1
        ))
        return [start, mid, end]
    }

    static func accountColor(for accountName: String) -> Color {
        if let skin = matchingHKCardSkin(for: accountName) {
            return Color(hex: skin.primaryHex)
        }
        let lower = accountName.lowercased()
        if lower.contains("master") {
            return Color(hex: "#DC2626")
        }
        return Color(hex: "#1D4ED8")
    }

    static func accountGradient(for account: PaymentAccount) -> [Color] {
        let stops = parseHexStops(account.colorHex)
        // 1. Respect explicit multi-stop gradient (from Apple Pay screenshot extraction, skin preset, or custom dual-color)
        if stops.count >= 2 {
            return stops.map { Color(hex: $0) }
        }
        // 2. Match authentic Hong Kong Apple Pay card skin by name / wallet keywords
        if let skin = matchingHKCardSkin(for: account.name, keywords: account.walletMatchKeywords) {
            return skin.colors
        }
        // 3. Fallback: generate rich metallic gradient from the stored single hex
        return gradientColors(fromHexString: account.colorHex)
    }

    static func primaryAccentColor(for account: PaymentAccount) -> Color {
        let colors = accountGradient(for: account)
        if colors.count >= 2 {
            return colors[1]
        }
        return colors.first ?? accountColor(for: account.name)
    }
}

extension Color {
    func toHexString() -> String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return "#1D4ED8"
        }
        return String(
            format: "#%02X%02X%02X",
            Int(round(max(0, min(1, r)) * 255)),
            Int(round(max(0, min(1, g)) * 255)),
            Int(round(max(0, min(1, b)) * 255))
        )
    }
}

struct SolidIconBadge: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 38
    var cornerRadius: CGFloat = 11
    var font: Font = .body.weight(.semibold)

    var body: some View {
        Image(systemName: systemName)
            .font(font)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct AccountPillTag: View {
    let name: String

    var body: some View {
        let tint = TapBookTheme.accountColor(for: name)
        Text(name)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
