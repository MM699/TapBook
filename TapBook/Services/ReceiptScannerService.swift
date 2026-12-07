import CoreImage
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
        guard let cgImage = normalizedCGImage(from: image) else {
            return ReceiptScanResult(amount: nil, currencyCode: "HKD", merchant: nil, date: nil, accountHint: nil, rawLines: [])
        }

        let lines = try await Task.detached(priority: .userInitiated) {
            let primaryLines = try recognizeTextLines(from: cgImage)
            let primaryResult = parseReceipt(lines: primaryLines)
            if primaryResult.amount != nil && primaryResult.merchant != nil {
                return primaryLines
            }

            // Retry with high-contrast monochrome enhancement for saturated colored screenshots
            // (e.g. white text on PayMe red or AlipayHK blue backgrounds).
            if let enhanced = highContrastMonochromeCGImage(from: cgImage) {
                let retryLines = try recognizeTextLines(from: enhanced)
                let retryResult = parseReceipt(lines: retryLines)
                let primaryScore = (primaryResult.amount != nil ? 2 : 0) + (primaryResult.merchant != nil ? 1 : 0)
                let retryScore = (retryResult.amount != nil ? 2 : 0) + (retryResult.merchant != nil ? 1 : 0)
                if retryScore > primaryScore {
                    return retryLines
                }
            }
            return primaryLines
        }.value

        return parseReceipt(lines: lines)
    }

    private static func normalizedCGImage(from image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cgImage = image.cgImage {
            return cgImage
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return rendered.cgImage
    }

    private static func highContrastMonochromeCGImage(from cgImage: CGImage) -> CGImage? {
        let ciImage = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        filter.setValue(1.8, forKey: kCIInputContrastKey)
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: nil)
        return context.createCGImage(output, from: output.extent)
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

        // Merge fragments on the same horizontal visual line
        var mergedLines: [String] = []
        var currentLineY: CGFloat?
        var currentSegments: [String] = []

        for observation in sorted {
            guard let text = observation.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            let y = observation.boundingBox.midY
            if let prevY = currentLineY, abs(prevY - y) <= 0.014 {
                currentSegments.append(text)
            } else {
                if !currentSegments.isEmpty {
                    mergedLines.append(currentSegments.joined(separator: " "))
                }
                currentLineY = y
                currentSegments = [text]
            }
        }
        if !currentSegments.isEmpty {
            mergedLines.append(currentSegments.joined(separator: " "))
        }

        return mergedLines
    }

    // MARK: - Hong Kong Receipt, Bill & E-Wallet Screenshot Parser

    static func parseReceipt(lines: [String]) -> ReceiptScanResult {
        let cleanedLines = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !isStatusBarNoise($0) }

        let joined = cleanedLines.joined(separator: "\n")
        let (amount, currency) = extractTotalAmount(from: cleanedLines)
        let merchant = extractMerchant(from: cleanedLines)
        let date = extractDate(from: joined)
        let accountHint = extractPaymentMethod(from: joined)

        return ReceiptScanResult(
            amount: amount,
            currencyCode: currency,
            merchant: merchant,
            date: date,
            accountHint: accountHint,
            rawLines: cleanedLines
        )
    }

    private static func isStatusBarNoise(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        // Pure clock like "8:23" or "12:52"
        if trimmed.range(of: #"^\d{1,2}:\d{2}(\s*(am|pm))?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        // Cellular / battery indicators like "LTE 91", "5G 85", "4G"
        if trimmed.range(of: #"^(lte|5g|4g|3g|wi-fi|wifi)(\s+\d{1,3}%?)?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        // PayMe streak counter like "+1"
        if trimmed.range(of: #"^\+\d{1,3}$"#, options: .regularExpression) != nil {
            return true
        }
        if lower == "lte" || lower == "5g" || lower == "4g" {
            return true
        }
        return false
    }

    private static func extractTotalAmount(from lines: [String]) -> (Double?, String) {
        let highPriorityKeywords = [
            "grand total", "net total", "amount due", "total due", "total amount",
            "合計", "總計", "總額", "總數", "實付", "應付", "折實", "消費總額", "合共", "共收",
            "消費", "付款金額", "交易金額", "已付款", "付款", "已支付", "支付", "轉帳",
            "港幣", "港元", "paid", "you paid"
        ]
        let mediumPriorityKeywords = ["total", "amount", "payable", "小計", "subtotal"]
        let ignoreLineKeywords = [
            "change", "找贖", "找續", "tendered", "收現金", "cash tendered",
            "新餘額", "餘額", "balance", "points", "積分", "member", "會員", "tel", "電話", "fax",
            "獎賞", "rewards"
        ]

        func matchCurrencyAndNumber(in text: String, requireCurrencyOrDecimal: Bool) -> (Double, String)? {
            // Note: avoid `\b` after decimals because CJK characters like `元` are `\w` in ICU regex.
            let currencyTokens = #"HK\$|HKD|港幣|港元|US\$|USD|美元|美金|JP¥|JPY|日元|日圓|CN¥|CNY|RMB|人民幣|GBP|£|EUR|€|TWD|NT\$|台幣|新台幣|MOP|澳門幣|\$"#
            let fullPattern = requireCurrencyOrDecimal
                ? "(\(currencyTokens))\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)(?![0-9])|(?<![:+0-9])([0-9][0-9,]*\\.[0-9]{2})(?![0-9])"
                : "(\(currencyTokens))?\\s*(?<![:+0-9])([0-9][0-9,]*(?:\\.[0-9]{1,2})?)(?![0-9])"

            guard let regex = try? NSRegularExpression(pattern: fullPattern, options: [.caseInsensitive]) else {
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
                    // Prefer explicit currency match if we already have one without currency
                    if let existing = best, !rawCurr.isEmpty || existing.1 == "HKD" {
                        best = (val, normalizeCurrency(rawCurr))
                    } else if best == nil {
                        best = (val, normalizeCurrency(rawCurr))
                    }
                }
            }
            return best
        }

        // Pass 1: High-priority total / payment sentence keywords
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

        // Pass 2: Medium-priority keywords ("TOTAL", "SUBTOTAL", etc.) — scan bottom-up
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

    private static let uiButtonNoise: Set<String> = [
        "成功", "成功！", "成功!", "付款成功", "交易成功", "轉帳成功", "支付成功",
        "完成", "確定", "返回", "關閉", "分享", "儲存",
        "查看獎賞專區", "獎賞專區", "查看詳情", "交易詳情",
        "done", "ok", "success", "successful", "payment successful", "view rewards", "share", "close"
    ]

    private static func isUIButtonOrStatus(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        if uiButtonNoise.contains(lower) { return true }
        let stripped = lower.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
        return uiButtonNoise.contains(stripped)
    }

    private static func extractMerchant(from lines: [String]) -> String? {
        // Pass 1: E-wallet & bank payment confirmation sentence patterns (PayMe, AlipayHK, FPS, etc.)
        // e.g. "您已付款港幣 32.50 元給商店 McDonald's" + next line "HK"
        // e.g. "You paid HK$32.50 to McDonald's HK"
        let sentencePatterns = [
            #"(?:給\s*商\s*[店戶]|付款給|支付給|轉帳給|付款予|支付予|轉帳予|給)\s*(.*)$"#,
            #"\bpaid\s+(?:hk\$|hkd|us\$|usd|\$)?\s*[0-9,]+(?:\.[0-9]{1,2})?\s+to\s+(.*)$"#,
            #"(?:商戶名稱|收款商戶|收款人|商戶|merchant|paid to|payee)\s*[:：]\s*(.*)$"#
        ]

        for (index, line) in lines.enumerated() {
            for pattern in sentencePatterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
                let nsRange = NSRange(line.startIndex..., in: line)
                if let match = regex.firstMatch(in: line, options: [], range: nsRange),
                   match.numberOfRanges >= 2,
                   let range = Range(match.range(at: 1), in: line) {
                    var merchant = String(line[range])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "。.!！,，"))

                    // Append wrapped merchant tail on next line (e.g. "McDonald's" + "\n" + "HK")
                    // or take the whole next line when the merchant wrapped right after "給商店".
                    if index + 1 < lines.count {
                        let nextLine = lines[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                        let maxTailLen = merchant.isEmpty ? 40 : 16
                        if !nextLine.isEmpty,
                           nextLine.count <= maxTailLen,
                           !isUIButtonOrStatus(nextLine),
                           nextLine.range(of: #"\d"#, options: .regularExpression) == nil {
                            merchant = merchant.isEmpty ? nextLine : "\(merchant) \(nextLine)"
                        }
                    }

                    if merchant.count >= 2 && !isUIButtonOrStatus(merchant) {
                        return merchant
                    }
                }
            }

            // Label-only line followed by merchant name on the next line (e.g. "商戶名稱\n大家樂")
            let trimmedLabel = line.trimmingCharacters(in: CharacterSet(charactersIn: " :："))
            let labelKeywords = ["商戶名稱", "收款商戶", "收款人", "商戶", "merchant", "paid to", "payee"]
            if labelKeywords.contains(trimmedLabel.lowercased()), index + 1 < lines.count {
                let candidate = lines[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 2 && candidate.count <= 40 && !isUIButtonOrStatus(candidate) {
                    return candidate
                }
            }
        }

        // Pass 2: Standard paper receipt header fallback (first clean header line near top)
        let noiseKeywords = [
            "receipt", "invoice", "welcome", "thank you", "official", "customer copy",
            "收據", "發票", "歡迎", "多謝", "顧客存根", "tel", "fax", "電話", "傳真",
            "date", "time", "日期", "時間", "shop", "flat", "floor", "g/f", "1/f", "2/f",
            "road", "street", "kowloon", "hong kong", "新界", "九龍", "香港", "地下", "舖", "號",
            "table", "枱號", "單號", "order", "cashier", "收銀", "消費", "新餘額",
            "成功", "完成", "獎賞", "已付款", "付款", "港幣"
        ]

        for line in lines.prefix(8) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 40 else { continue }
            if isUIButtonOrStatus(trimmed) { continue }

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
        // PayMe explicit name OR signature PayMe confirmation screen phrases
        if lower.contains("payme")
            || lower.contains("查看獎賞專區")
            || (lower.contains("您已付款港幣") && lower.contains("給商店"))
            || (lower.contains("view rewards") && lower.contains("you paid")) {
            return "PayMe"
        }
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
        case "", "$", "HK$", "HKD", "港幣", "港元": return "HKD"
        case "US$", "USD", "美元", "美金": return "USD"
        case "JP¥", "JPY", "日元", "日圓": return "JPY"
        case "CN¥", "CNY", "RMB", "人民幣": return "CNY"
        case "£", "GBP": return "GBP"
        case "€", "EUR": return "EUR"
        case "NT$", "TWD", "台幣", "新台幣": return "TWD"
        case "MOP", "澳門幣": return "MOP"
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
