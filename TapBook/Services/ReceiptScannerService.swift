import Foundation
import SwiftUI
import UIKit
import Vision
import VisionKit

struct ReceiptScanResult: Sendable {
    let amount: Double?
    let currencyCode: String
    let merchant: String?
    let date: Date?
    let accountHint: String?
    let rawLines: [String]
}

enum ReceiptScannerService {
    static func scan(image: UIImage) async throws -> ReceiptScanResult {
        guard let cgImage = image.cgImage else {
            return ReceiptScanResult(amount: nil, currencyCode: "HKD", merchant: nil, date: nil, accountHint: nil, rawLines: [])
        }

        let lines = try await Task.detached(priority: .userInitiated) {
            try recognizeTextLines(from: cgImage)
        }.value

        return parseReceipt(lines: lines)
    }

    private static func recognizeTextLines(from cgImage: CGImage) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        // Sort top-to-bottom (Vision coordinates have y=1 at top, y=0 at bottom), then left-to-right
        let sorted = observations.sorted { lhs, rhs in
            let yDiff = abs(lhs.boundingBox.midY - rhs.boundingBox.midY)
            if yDiff > 0.015 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        return sorted.compactMap { observation in
            observation.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    // MARK: - Hong Kong Receipt & Bill Parser

    static func parseReceipt(lines: [String]) -> ReceiptScanResult {
        let joined = lines.joined(separator: "\n")
        let (amount, currency) = extractTotalAmount(from: lines)
        let merchant = extractMerchant(from: lines)
        let date = extractDate(from: joined)
        let accountHint = extractPaymentMethod(from: joined)

        return ReceiptScanResult(
            amount: amount,
            currencyCode: currency,
            merchant: merchant,
            date: date,
            accountHint: accountHint,
            rawLines: lines
        )
    }

    private static func extractTotalAmount(from lines: [String]) -> (Double?, String) {
        let highPriorityKeywords = [
            "grand total", "net total", "amount due", "total due", "total amount",
            "合計", "總計", "總額", "總數", "實付", "應付", "折實", "消費總額", "合共", "共收",
            "消費", "付款金額", "交易金額"
        ]
        let mediumPriorityKeywords = ["total", "amount", "payable", "小計", "subtotal"]
        let ignoreLineKeywords = [
            "change", "找贖", "找續", "tendered", "收現金", "cash tendered",
            "新餘額", "餘額", "balance", "points", "積分", "member", "會員", "tel", "電話", "fax"
        ]

        func matchCurrencyAndNumber(in text: String, requireCurrencyOrDecimal: Bool) -> (Double, String)? {
            let pattern = requireCurrencyOrDecimal
                ? #"(HK\$|HKD|US\$|USD|JP¥|JPY|CN¥|CNY|RMB|GBP|£|EUR|€|TWD|NT\$|MOP|\$)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)|([0-9][0-9,]*\.[0-9]{2})\b"#
                : #"(HK\$|HKD|US\$|USD|JP¥|JPY|CN¥|CNY|RMB|GBP|£|EUR|€|TWD|NT\$|MOP|\$)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#

            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            let nsRange = NSRange(text.startIndex..., in: text)
            let matches = regex.matches(in: text, options: [], range: nsRange)
            var best: (Double, String)?

            for match in matches {
                var rawCurr = ""
                var rawNum = ""
                if match.numberOfRanges >= 3, match.range(at: 2).location != NSNotFound,
                   let numRange = Range(match.range(at: 2), in: text) {
                    rawNum = String(text[numRange])
                    if match.range(at: 1).location != NSNotFound,
                       let currRange = Range(match.range(at: 1), in: text) {
                        rawCurr = String(text[currRange])
                    }
                } else if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound,
                          let numRange = Range(match.range(at: 3), in: text) {
                    rawNum = String(text[numRange])
                }

                let cleaned = rawNum.replacingOccurrences(of: ",", with: "")
                if let val = Double(cleaned), val > 0, val < 500_000 {
                    // Prefer the right-most / latest match on a total line
                    best = (val, normalizeCurrency(rawCurr))
                }
            }
            return best
        }

        // Pass 1: High-priority total keywords (check current line, then next line if split across 2 lines)
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            if ignoreLineKeywords.contains(where: { lower.contains($0) }) { continue }
            if highPriorityKeywords.contains(where: { lower.contains($0) }) {
                if let hit = matchCurrencyAndNumber(in: line, requireCurrencyOrDecimal: false) {
                    return (hit.0, hit.1)
                }
                if index + 1 < lines.count {
                    let nextLine = lines[index + 1]
                    let nextLower = nextLine.lowercased()
                    if !ignoreLineKeywords.contains(where: { nextLower.contains($0) }),
                       let hit = matchCurrencyAndNumber(in: nextLine, requireCurrencyOrDecimal: false) {
                        return (hit.0, hit.1)
                    }
                }
            }
        }

        // Pass 2: Medium-priority keywords ("TOTAL", "SUBTOTAL", etc.) — scan bottom-up so final TOTAL wins
        for index in stride(from: lines.count - 1, through: 0, by: -1) {
            let line = lines[index]
            let lower = line.lowercased()
            if ignoreLineKeywords.contains(where: { lower.contains($0) }) { continue }
            if mediumPriorityKeywords.contains(where: { lower.contains($0) }) {
                if let hit = matchCurrencyAndNumber(in: line, requireCurrencyOrDecimal: false) {
                    return (hit.0, hit.1)
                }
                if index + 1 < lines.count,
                   let hit = matchCurrencyAndNumber(in: lines[index + 1], requireCurrencyOrDecimal: false) {
                    return (hit.0, hit.1)
                }
            }
        }

        // Pass 3: Fallback — largest currency-prefixed or .XX amount across non-ignored lines
        var maxHit: (Double, String)?
        for line in lines {
            let lower = line.lowercased()
            if ignoreLineKeywords.contains(where: { lower.contains($0) }) { continue }
            if let hit = matchCurrencyAndNumber(in: line, requireCurrencyOrDecimal: true) {
                if maxHit == nil || hit.0 > maxHit!.0 {
                    maxHit = hit
                }
            }
        }
        return (maxHit?.0, maxHit?.1 ?? "HKD")
    }

    private static func extractMerchant(from lines: [String]) -> String? {
        let noiseKeywords = [
            "receipt", "invoice", "welcome", "thank you", "official", "customer copy",
            "收據", "發票", "歡迎", "多謝", "顧客存根", "tel", "fax", "電話", "傳真",
            "date", "time", "日期", "時間", "shop", "flat", "floor", "g/f", "1/f", "2/f",
            "road", "street", "kowloon", "hong kong", "新界", "九龍", "香港", "地下", "舖", "號",
            "table", "枱號", "單號", "order", "cashier", "收銀", "消費", "新餘額"
        ]

        // Prefer the first clean header line near the top of the receipt
        for line in lines.prefix(6) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 40 else { continue }

            let lower = trimmed.lowercased()
            if noiseKeywords.contains(where: { lower.contains($0) }) { continue }

            // Skip lines that are mostly digits / symbols / prices
            let letterCount = trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
            if letterCount >= 2 {
                return trimmed
            }
        }
        return nil
    }

    private static func extractDate(from text: String) -> Date? {
        let patterns: [(String, [String])] = [
            (#"\b(20[2-3][0-9])[-/\.](\d{1,2})[-/\.](\d{1,2})\b"#, ["yyyy-MM-dd", "yyyy/MM/dd", "yyyy.MM.dd"]),
            (#"\b(\d{1,2})[-/\.](0?[1-9]|1[0-2])[-/\.](20[2-3][0-9])\b"#, ["dd/MM/yyyy", "dd-MM-yyyy", "dd.MM.yyyy"]),
            (#"(20[2-3][0-9])年(\d{1,2})月(\d{1,2})日"#, ["yyyy年M月d日"])
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for (pattern, formats) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsRange = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let range = Range(match.range, in: text) {
                let matched = String(text[range])
                for format in formats {
                    formatter.dateFormat = format
                    if let parsed = formatter.date(from: matched) {
                        return parsed
                    }
                }
            }
        }
        return nil
    }

    private static func extractPaymentMethod(from text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("octopus") || lower.contains("八達通") { return "八達通" }
        if lower.contains("payme") { return "PayMe" }
        if lower.contains("alipay") || lower.contains("支付寶") { return "AlipayHK" }
        if lower.contains("amex") || lower.contains("american express") { return "AE" }
        if lower.contains("mastercard") || lower.contains("master card") { return "Mastercard" }
        if lower.contains("visa") { return "Visa" }
        if lower.contains("cash") || lower.contains("現金") { return "現金" }
        return nil
    }

    private static func normalizeCurrency(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch upper {
        case "", "$", "HK$", "HKD": return "HKD"
        case "US$", "USD": return "USD"
        case "JP¥", "JPY": return "JPY"
        case "CN¥", "CNY", "RMB": return "CNY"
        case "£", "GBP": return "GBP"
        case "€", "EUR": return "EUR"
        case "NT$", "TWD": return "TWD"
        case "MOP": return "MOP"
        default: return upper
        }
    }
}

// MARK: - SwiftUI Wrapper for Apple's Built-In Document Camera

struct DocumentCameraView: UIViewControllerRepresentable {
    let onScan: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, dismiss: dismiss)
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage) -> Void
        let dismiss: DismissAction

        init(onScan: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onScan = onScan
            self.dismiss = dismiss
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 {
                let firstPage = scan.imageOfPage(at: 0)
                onScan(firstPage)
            }
            dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            dismiss()
        }
    }
}
