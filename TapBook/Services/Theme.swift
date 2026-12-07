import SwiftUI
import UIKit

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

    static func accountColor(for accountName: String) -> Color {
        let lower = accountName.lowercased()
        if lower.contains("八達通") || lower.contains("octopus") {
            return Color(hex: "#EA580C")
        }
        if lower.contains("payme") {
            return Color(hex: "#E11D48")
        }
        if lower.contains("alipay") || lower.contains("支付寶") {
            return Color(hex: "#0EA5E9")
        }
        if lower.contains("paypal") {
            return Color(hex: "#1D4ED8")
        }
        if lower.contains("ae") || lower.contains("amex") || lower.contains("american express") {
            return Color(hex: "#0284C7")
        }
        if lower.contains("hsbc") || lower.contains("滙豐") || lower.contains("master") || lower.contains("dbs") {
            return Color(hex: "#DC2626")
        }
        if lower.contains("hang seng") || lower.contains("恒生") {
            return Color(hex: "#059669")
        }
        if lower.contains("citi") {
            return Color(hex: "#1E40AF")
        }
        if lower.contains("standard chartered") || lower.contains("scb") || lower.contains("渣打") {
            return Color(hex: "#0F766E")
        }
        if lower.contains("bochk") || lower.contains("中銀") {
            return Color(hex: "#991B1B")
        }
        if lower.contains("mox") {
            return Color(hex: "#0D9488")
        }
        if lower.contains("現金") || lower.contains("cash") {
            return Color(hex: "#059669")
        }
        return Color(hex: "#1D4ED8")
    }

    static func accountGradient(for account: PaymentAccount) -> [Color] {
        let lower = account.name.lowercased()
        if lower.contains("八達通") || lower.contains("octopus") {
            return [Color(hex: "#C2410C"), Color(hex: "#F97316")]
        }
        if lower.contains("payme") {
            return [Color(hex: "#9F1239"), Color(hex: "#E11D48")]
        }
        if lower.contains("alipay") || lower.contains("支付寶") {
            return [Color(hex: "#1D4ED8"), Color(hex: "#0EA5E9")]
        }
        if lower.contains("ae") || lower.contains("amex") || lower.contains("american express") {
            return [Color(hex: "#075985"), Color(hex: "#0284C7")]
        }
        if lower.contains("hsbc") || lower.contains("滙豐") || lower.contains("master") || lower.contains("dbs") {
            return [Color(hex: "#991B1B"), Color(hex: "#DC2626")]
        }
        if lower.contains("hang seng") || lower.contains("恒生") {
            return [Color(hex: "#065F46"), Color(hex: "#10B981")]
        }
        if lower.contains("standard chartered") || lower.contains("scb") || lower.contains("渣打") {
            return [Color(hex: "#115E59"), Color(hex: "#14B8A6")]
        }
        if lower.contains("bochk") || lower.contains("中銀") {
            return [Color(hex: "#7F1D1D"), Color(hex: "#B91C1C")]
        }
        if lower.contains("mox") {
            return [Color(hex: "#0F766E"), Color(hex: "#06B6D4")]
        }
        let base = Color(hex: account.colorHex)
        return [base, base.opacity(0.82)]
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
