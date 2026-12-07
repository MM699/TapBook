import CoreGraphics
import SwiftUI
import UIKit
import Vision

/// Extracts a realistic multi-stop card gradient on-device from an Apple Pay screenshot or card photo.
enum CardArtworkColorExtractor {
    struct ExtractedGradient {
        let hexStops: [String]
        let detectedCardRect: Bool

        var storageString: String {
            hexStops.joined(separator: ",")
        }
    }

    static func extractGradient(from image: UIImage) async -> ExtractedGradient {
        let normalized = normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else {
            return ExtractedGradient(hexStops: ["#1E3A8A", "#2563EB", "#0284C7"], detectedCardRect: false)
        }

        // 1. Try locating a credit-card-shaped rectangle (Apple Wallet card or physical card) via Vision
        let (croppedImage, foundRect) = await cropToCardRegion(cgImage: cgImage)

        // 2. Sample pixels into a compact RGBA grid and cluster dominant colors
        let hexStops = computeGradientStops(from: croppedImage)
        return ExtractedGradient(hexStops: hexStops, detectedCardRect: foundRect)
    }

    // MARK: - Card Region Detection

    private static func cropToCardRegion(cgImage: CGImage) async -> (CGImage, Bool) {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let aspect = height / max(width, 1)

        // Attempt Vision rectangle detection first (matches ISO credit card aspect ~1.586:1)
        if let rect = await detectCardRectangle(in: cgImage) {
            // Convert normalized Vision rect (origin bottom-left) to CGImage pixel rect (origin top-left)
            let x = rect.origin.x * width
            let y = (1.0 - rect.origin.y - rect.size.height) * height
            let w = rect.size.width * width
            let h = rect.size.height * height

            // Inset slightly (7%) to avoid rounded-corner background bleed and drop shadows
            let insetX = w * 0.07
            let insetY = h * 0.07
            let cropRect = CGRect(
                x: max(0, x + insetX),
                y: max(0, y + insetY),
                width: max(16, min(width - (x + insetX), w - insetX * 2)),
                height: max(16, min(height - (y + insetY), h - insetY * 2))
            ).integral

            if let cropped = cgImage.cropping(to: cropRect) {
                return (cropped, true)
            }
        }

        // Fallback for full-screen portrait iPhone screenshots of Apple Wallet:
        // The selected Apple Pay card sits in the upper-middle band (roughly y: 14%...44%, x: 8%...92%).
        if aspect > 1.45 {
            let cropRect = CGRect(
                x: width * 0.08,
                y: height * 0.14,
                width: width * 0.84,
                height: height * 0.30
            ).integral
            if let cropped = cgImage.cropping(to: cropRect) {
                return (cropped, false)
            }
        }

        // Already cropped card photo / landscape card image: trim 6% margins
        let cropRect = CGRect(
            x: width * 0.06,
            y: height * 0.06,
            width: width * 0.88,
            height: height * 0.88
        ).integral
        return (cgImage.cropping(to: cropRect) ?? cgImage, false)
    }

    private static func detectCardRectangle(in cgImage: CGImage) async -> CGRect? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectRectanglesRequest()
                request.maximumObservations = 4
                request.minimumConfidence = 0.65
                request.minimumSize = 0.22
                request.minimumAspectRatio = 0.48
                request.maximumAspectRatio = 0.82

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    // Prefer the largest card-like rectangle in the upper 70% of the frame
                    let best = observations
                        .filter { obs in
                            let box = obs.boundingBox
                            let ratio = box.width / max(box.height, 0.001)
                            return ratio >= 1.2 && ratio <= 2.1 && box.maxY >= 0.35
                        }
                        .max { lhs, rhs in
                            (lhs.boundingBox.width * lhs.boundingBox.height) < (rhs.boundingBox.width * rhs.boundingBox.height)
                        }
                    continuation.resume(returning: best?.boundingBox)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - Spatial & Clustered Color Extraction

    private struct RGBPixel {
        var r: Double
        var g: Double
        var b: Double
        var diagPos: Double // 0.0 (top-left) -> 1.0 (bottom-right)

        var luminance: Double {
            0.299 * r + 0.587 * g + 0.114 * b
        }

        var saturation: Double {
            let maxV = max(r, max(g, b))
            let minV = min(r, min(g, b))
            guard maxV > 0.001 else { return 0 }
            return (maxV - minV) / maxV
        }

        func distanceSquared(to other: RGBPixel) -> Double {
            let dr = r - other.r
            let dg = g - other.g
            let db = b - other.b
            return dr * dr + dg * dg + db * db
        }
    }

    private static func computeGradientStops(from cgImage: CGImage) -> [String] {
        let sampleW = 48
        let sampleH = 30
        var rawBytes = [UInt8](repeating: 0, count: sampleW * sampleH * 4)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rawBytes,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return ["#1E3A8A", "#2563EB", "#0284C7"]
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        var allPixels: [RGBPixel] = []
        allPixels.reserveCapacity(sampleW * sampleH)

        for y in 0..<sampleH {
            for x in 0..<sampleW {
                let idx = (y * sampleW + x) * 4
                let a = Double(rawBytes[idx + 3]) / 255.0
                guard a > 0.5 else { continue }
                let r = Double(rawBytes[idx]) / 255.0
                let g = Double(rawBytes[idx + 1]) / 255.0
                let b = Double(rawBytes[idx + 2]) / 255.0
                let diag = (Double(x) / Double(sampleW - 1) + Double(y) / Double(sampleH - 1)) * 0.5
                allPixels.append(RGBPixel(r: r, g: g, b: b, diagPos: diag))
            }
        }

        guard !allPixels.isEmpty else {
            return ["#1E3A8A", "#2563EB", "#0284C7"]
        }

        // Filter out pure white UI background pixels if enough non-white pixels exist
        let nonWhite = allPixels.filter { !($0.luminance > 0.94 && $0.saturation < 0.08) }
        let workingPixels = nonWhite.count >= allPixels.count / 4 ? nonWhite : allPixels

        // Run deterministic k-means clustering (k = 5)
        let k = 5
        var centroids: [RGBPixel] = (0..<k).map { i in
            let index = min(workingPixels.count - 1, (i * workingPixels.count) / k)
            return workingPixels[index]
        }

        var assignments = [Int](repeating: 0, count: workingPixels.count)
        for _ in 0..<12 {
            var changed = false
            for (i, pixel) in workingPixels.enumerated() {
                var bestIdx = 0
                var bestDist = Double.greatestFiniteMagnitude
                for (cIdx, centroid) in centroids.enumerated() {
                    let dist = pixel.distanceSquared(to: centroid)
                    if dist < bestDist {
                        bestDist = dist
                        bestIdx = cIdx
                    }
                }
                if assignments[i] != bestIdx {
                    assignments[i] = bestIdx
                    changed = true
                }
            }
            if !changed { break }

            var sumR = [Double](repeating: 0, count: k)
            var sumG = [Double](repeating: 0, count: k)
            var sumB = [Double](repeating: 0, count: k)
            var sumDiag = [Double](repeating: 0, count: k)
            var counts = [Int](repeating: 0, count: k)

            for (i, pixel) in workingPixels.enumerated() {
                let c = assignments[i]
                sumR[c] += pixel.r
                sumG[c] += pixel.g
                sumB[c] += pixel.b
                sumDiag[c] += pixel.diagPos
                counts[c] += 1
            }

            for c in 0..<k where counts[c] > 0 {
                let n = Double(counts[c])
                centroids[c] = RGBPixel(
                    r: sumR[c] / n,
                    g: sumG[c] / n,
                    b: sumB[c] / n,
                    diagPos: sumDiag[c] / n
                )
            }
        }

        // Score clusters by population + vibrancy bonus so iconic accents on dark cards survive
        var clusterCounts = [Int](repeating: 0, count: k)
        for c in assignments { clusterCounts[c] += 1 }

        struct ScoredCluster {
            let color: RGBPixel
            let count: Int
            let score: Double
        }

        let total = Double(workingPixels.count)
        let ranked = (0..<k)
            .filter { clusterCounts[$0] > 0 }
            .map { idx -> ScoredCluster in
                let fraction = Double(clusterCounts[idx]) / total
                let col = centroids[idx]
                // Balance dominance with saturation so card body + signature accent both appear
                let score = fraction * (1.0 + col.saturation * 0.75)
                return ScoredCluster(color: col, count: clusterCounts[idx], score: score)
            }
            .sorted { $0.score > $1.score }

        // Select up to 3 visually distinct colors
        var picked: [RGBPixel] = []
        for candidate in ranked {
            let isDistinct = picked.allSatisfy { existing in
                existing.distanceSquared(to: candidate.color) > 0.018
            }
            if isDistinct || picked.isEmpty {
                picked.append(candidate.color)
            }
            if picked.count == 3 { break }
        }

        // If card is monochrome / solid color, synthesize a rich metallic companion gradient
        if picked.count == 1, let base = picked.first {
            let darker = adjustForCardLegibility(RGBPixel(
                r: max(0.04, base.r * 0.72),
                g: max(0.04, base.g * 0.72),
                b: max(0.04, base.b * 0.72),
                diagPos: 0.1
            ))
            let mid = adjustForCardLegibility(base)
            let highlight = adjustForCardLegibility(RGBPixel(
                r: min(1.0, base.r * 1.18 + 0.06),
                g: min(1.0, base.g * 1.18 + 0.06),
                b: min(1.0, base.b * 1.18 + 0.06),
                diagPos: 0.9
            ))
            return [toHex(darker), toHex(mid), toHex(highlight)]
        }

        // Preserve diagonal spatial order from the real card (top-left -> center -> bottom-right)
        let ordered = picked
            .sorted { $0.diagPos < $1.diagPos }
            .map { adjustForCardLegibility($0) }

        return ordered.map { toHex($0) }
    }

    /// Ensures white card typography remains crisp and legible even if the source card is white/silver.
    private static func adjustForCardLegibility(_ pixel: RGBPixel) -> RGBPixel {
        let maxLuminance = 0.62
        if pixel.luminance <= maxLuminance {
            // Avoid pitch-black flatness by lifting pure zero slightly
            if pixel.luminance < 0.06 {
                return RGBPixel(
                    r: max(pixel.r, 0.07),
                    g: max(pixel.g, 0.08),
                    b: max(pixel.b, 0.11),
                    diagPos: pixel.diagPos
                )
            }
            return pixel
        }
        // Gracefully deepen bright pastel/silver tones while preserving hue
        let scale = maxLuminance / max(pixel.luminance, 0.001)
        return RGBPixel(
            r: max(0, min(1, pixel.r * scale)),
            g: max(0, min(1, pixel.g * scale)),
            b: max(0, min(1, pixel.b * scale)),
            diagPos: pixel.diagPos
        )
    }

    private static func toHex(_ pixel: RGBPixel) -> String {
        let r = Int(round(max(0, min(1, pixel.r)) * 255.0))
        let g = Int(round(max(0, min(1, pixel.g)) * 255.0))
        let b = Int(round(max(0, min(1, pixel.b)) * 255.0))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private static func normalizeOrientation(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
