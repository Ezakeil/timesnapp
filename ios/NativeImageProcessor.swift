import Foundation
import UIKit
import CoreGraphics
import ImageIO

/// Hardware-accelerated image burn pipeline for iOS.
///
/// Uses UIImage(data:) → CGContext → UIImageJPEGRepresentation.
/// Core Graphics is GPU-backed on iOS — entire pipeline stays in native heap.
class NativeImageProcessor {

    static func burnOverlay(
        jpegData: Data,
        viewportAspect: Double,
        timeStr: String,
        dateStr: String,
        address: String,
        isOnline: Bool,
        fontWhite: Bool,
        contrast: Double
    ) -> Data? {
        // 1. Decode JPEG (hardware decoder, auto EXIF rotation)
        guard let srcImage = UIImage(data: jpegData) else { return nil }
        guard let cgImage = srcImage.cgImage else { return nil }

        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)

        // 2. Crop to viewport aspect ratio
        let vA = CGFloat(viewportAspect)
        let cropW: CGFloat
        let cropH: CGFloat
        let cropX: CGFloat
        let cropY: CGFloat

        if imgW / imgH > vA {
            cropH = imgH
            cropW = min(imgH * vA, imgW)
            cropX = (imgW - cropW) / 2.0
            cropY = 0
        } else {
            cropW = imgW
            cropH = min(imgW / vA, imgH)
            cropX = 0
            cropY = (imgH - cropH) / 2.0
        }

        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        guard let croppedCG = cgImage.cropping(to: cropRect) else { return nil }

        let w = Int(cropW)
        let h = Int(cropH)

        // 3. Create bitmap context and draw overlay
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Flip coordinate system for UIKit-style drawing
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        // Draw cropped image
        ctx.draw(croppedCG, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))

        // Draw modern overlay
        drawModernOverlay(
            ctx: ctx, w: w, h: h,
            timeStr: timeStr, dateStr: dateStr, address: address,
            isOnline: isOnline, fontWhite: fontWhite, contrast: Float(contrast)
        )

        // 4. Encode to JPEG
        guard let outCG = ctx.makeImage() else { return nil }
        let outImage = UIImage(cgImage: outCG)
        return outImage.jpegData(compressionQuality: 0.92)
    }

    // MARK: - Modern overlay
    private static func drawModernOverlay(
        ctx: CGContext, w: Int, h: Int,
        timeStr: String, dateStr: String, address: String,
        isOnline: Bool, fontWhite: Bool, contrast: Float
    ) {
        let scale = CGFloat(w) / 1080.0
        let pad: CGFloat = 16.0 * scale
        let margin: CGFloat = 14.0 * scale
        let cornerR: CGFloat = 12.0 * scale
        let textColor: UIColor = fontWhite ? .white : .black
        let bgAlpha = CGFloat(contrast)

        // Push graphics state so UIKit string drawing works
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        // ── Timestamp card (top-right) ───────────────────────────────────────
        let timeFont = UIFont.systemFont(ofSize: 28 * scale, weight: .medium)
        let dateFont = UIFont.systemFont(ofSize: 15 * scale, weight: .regular)
        let addrFont = UIFont.systemFont(ofSize: 12 * scale, weight: .regular)

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: timeFont,
            .foregroundColor: textColor
        ]
        let dateAttrs: [NSAttributedString.Key: Any] = [
            .font: dateFont,
            .foregroundColor: textColor.withAlphaComponent(0.68)
        ]
        let addrAttrs: [NSAttributedString.Key: Any] = [
            .font: addrFont,
            .foregroundColor: textColor.withAlphaComponent(0.52)
        ]

        let timeSize = (timeStr as NSString).size(withAttributes: timeAttrs)
        let dateSize = (dateStr as NSString).size(withAttributes: dateAttrs)

        // Wrap address
        let maxAddrW: CGFloat = 260 * scale
        var addrLines: [String] = []
        if !address.isEmpty {
            let words = address.split(separator: " ")
            var line = ""
            for word in words {
                let test = line.isEmpty ? String(word) : "\(line) \(word)"
                let testW = (test as NSString).size(withAttributes: addrAttrs).width
                if testW > maxAddrW && !line.isEmpty {
                    addrLines.append(line)
                    line = String(word)
                } else {
                    line = test
                }
            }
            if !line.isEmpty { addrLines.append(line) }
        }

        let addrLineH: CGFloat = addrFont.lineHeight + 2 * scale
        let maxTextW = max(timeSize.width, max(dateSize.width,
            addrLines.isEmpty ? 0 : addrLines.map { ($0 as NSString).size(withAttributes: addrAttrs).width }.max() ?? 0
        ))

        let blockW = maxTextW + pad * 2
        let gap1: CGFloat = 3 * scale
        let gap2: CGFloat = 5 * scale
        let blockH = pad + timeSize.height + gap1 + dateSize.height +
            (addrLines.isEmpty ? 0 : gap2 + CGFloat(addrLines.count) * addrLineH) +
            pad * 0.7

        let bx = CGFloat(w) - blockW - margin
        let by = margin

        // Background + border
        let cardRect = CGRect(x: bx, y: by, width: blockW, height: blockH)
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: cornerR)

        ctx.setFillColor(UIColor.black.withAlphaComponent(bgAlpha).cgColor)
        ctx.addPath(cardPath.cgPath)
        ctx.fillPath()

        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
        ctx.setLineWidth(1 * scale)
        ctx.addPath(cardPath.cgPath)
        ctx.strokePath()

        // Text (right-aligned)
        let rightX = bx + blockW - pad
        var ty = by + pad
        let timeRect = CGRect(x: rightX - timeSize.width, y: ty, width: timeSize.width, height: timeSize.height)
        (timeStr as NSString).draw(in: timeRect, withAttributes: timeAttrs)

        ty += timeSize.height + gap1
        let dateRect = CGRect(x: rightX - dateSize.width, y: ty, width: dateSize.width, height: dateSize.height)
        (dateStr as NSString).draw(in: dateRect, withAttributes: dateAttrs)

        if !addrLines.isEmpty {
            ty += dateSize.height + gap2
            for line in addrLines {
                let lineW = (line as NSString).size(withAttributes: addrAttrs).width
                let lineRect = CGRect(x: rightX - lineW, y: ty, width: lineW, height: addrLineH)
                (line as NSString).draw(in: lineRect, withAttributes: addrAttrs)
                ty += addrLineH
            }
        }

        // ── Status badge (top-left) ──────────────────────────────────────────
        let statusText = isOnline ? "Live" : "Offline"
        let statusFont = UIFont.systemFont(ofSize: 13 * scale, weight: .medium)
        let statusAttrs: [NSAttributedString.Key: Any] = [
            .font: statusFont,
            .foregroundColor: textColor
        ]
        let statusSize = (statusText as NSString).size(withAttributes: statusAttrs)
        let dotR: CGFloat = 4.5 * scale
        let statusGap: CGFloat = 7 * scale
        let sBadgeW = pad + dotR * 2 + statusGap + statusSize.width + pad
        let sBadgeH = pad * 0.8 + statusSize.height + pad * 0.8

        let sRect = CGRect(x: margin, y: margin, width: sBadgeW, height: sBadgeH)
        let sPath = UIBezierPath(roundedRect: sRect, cornerRadius: cornerR)
        ctx.setFillColor(UIColor.black.withAlphaComponent(bgAlpha).cgColor)
        ctx.addPath(sPath.cgPath)
        ctx.fillPath()
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
        ctx.addPath(sPath.cgPath)
        ctx.strokePath()

        // Dot
        let dotColor = isOnline ? UIColor(red: 0.31, green: 0.90, blue: 0.63, alpha: 1) : UIColor(red: 1, green: 0.71, blue: 0.16, alpha: 1)
        let dotCx = margin + pad + dotR
        let dotCy = margin + sBadgeH / 2
        ctx.setFillColor(dotColor.cgColor)
        ctx.fillEllipse(in: CGRect(x: dotCx - dotR, y: dotCy - dotR, width: dotR * 2, height: dotR * 2))

        // Status text
        let stx = dotCx + dotR + statusGap
        let sty = margin + (sBadgeH - statusSize.height) / 2
        (statusText as NSString).draw(at: CGPoint(x: stx, y: sty), withAttributes: statusAttrs)

        // ── Watermark (bottom-left) ──────────────────────────────────────────
        let wmAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13 * scale, weight: .regular),
            .foregroundColor: textColor.withAlphaComponent(0.28)
        ]
        let wmSize = ("TimeSnap" as NSString).size(withAttributes: wmAttrs)
        ("TimeSnap" as NSString).draw(at: CGPoint(x: margin, y: CGFloat(h) - margin - wmSize.height), withAttributes: wmAttrs)
    }
}
