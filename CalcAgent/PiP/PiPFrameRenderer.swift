//
//  PiPFrameRenderer.swift
//  CalcAgent
//
//  PiP can only show video. This file draws the CalcAgent card
//  (title, expression, answer) into a video frame (CMSampleBuffer).
//
//  Folder in Xcode: CalcAgent/PiP/
//  Target membership: CalcAgent
//

import UIKit
import CoreMedia
import CoreVideo

/// What the floating window shows.
struct PiPContent: Equatable {
    var expression: String
    var answer: String
    var isError: Bool

    static let waiting = PiPContent(expression: "Waiting for a question…", answer: "—", isError: false)
}

@MainActor
struct PiPFrameRenderer {

    /// 2:1 frame. PiP uses this aspect ratio for the floating window.
    let width = 720
    let height = 360

    /// Draws `content` and wraps it in a sample buffer that displays immediately.
    func makeSampleBuffer(for content: PiPContent) -> CMSampleBuffer? {
        guard let pixelBuffer = makePixelBuffer(for: content) else { return nil }
        return wrapInSampleBuffer(pixelBuffer)
    }

    // MARK: - Drawing

    private func makePixelBuffer(for content: PiPContent) -> CVPixelBuffer? {
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]

        var newBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                         kCVPixelFormatType_32BGRA,
                                         attributes as CFDictionary, &newBuffer)
        guard status == kCVReturnSuccess, let pixelBuffer = newBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        // Core Graphics draws upside down compared with UIKit; flip it.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        drawCard(content, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    private func drawCard(_ content: PiPContent, in bounds: CGRect) {
        // Dark background
        UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1).setFill()
        UIRectFill(bounds)

        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineBreakMode = .byClipping

        // Title
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 30, weight: .heavy),
            .foregroundColor: UIColor(red: 0.35, green: 0.62, blue: 1.0, alpha: 1),
            .kern: 6,
            .paragraphStyle: centered
        ]
        NSAttributedString(string: "CALCAGENT", attributes: titleAttributes)
            .draw(in: CGRect(x: 20, y: 22, width: bounds.width - 40, height: 40))

        // Expression, drawn as the solved equation "12 × 8 = 96" (or
        // "12 ÷ 0 = Error"). The screen capture also sees this window, and the
        // parser skips solved equations, so CalcAgent never reads its own
        // answer back as a new question.
        let expressionText: String
        if content == .waiting {
            expressionText = content.expression
        } else {
            expressionText = "\(content.expression) = \(content.isError ? "Error" : content.answer)"
        }
        // Shrink long sums ("3 + 44 + 6 + 12 + 8 = 73") so they always fit.
        // Never cut off with "…": a cut-off sum could be read back as a question.
        let expressionSize = fittingFontSize(for: expressionText, maxWidth: bounds.width - 40,
                                             maxSize: 44, minSize: 16, weight: .semibold)
        let expressionAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: expressionSize, weight: .semibold),
            .foregroundColor: UIColor(white: 0.85, alpha: 1),
            .paragraphStyle: centered
        ]
        NSAttributedString(string: expressionText, attributes: expressionAttributes)
            .draw(in: CGRect(x: 20, y: 78, width: bounds.width - 40, height: 64))

        // Answer, as large as fits
        let answerColor = content.isError
            ? UIColor(red: 1.0, green: 0.38, blue: 0.35, alpha: 1)
            : UIColor(red: 0.30, green: 0.90, blue: 0.50, alpha: 1)
        let answerRect = CGRect(x: 20, y: 150, width: bounds.width - 40, height: 190)
        let fontSize = fittingFontSize(for: content.answer, maxWidth: answerRect.width,
                                       maxSize: content.isError ? 70 : 150, minSize: 36, weight: .bold)
        let answerAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: answerColor,
            .paragraphStyle: centered
        ]
        let answerString = NSAttributedString(string: content.answer, attributes: answerAttributes)
        let answerHeight = answerString.size().height
        answerString.draw(in: CGRect(x: answerRect.minX,
                                     y: answerRect.midY - answerHeight / 2,
                                     width: answerRect.width,
                                     height: answerHeight))
    }

    /// Largest font size (from maxSize down) at which `text` fits in `maxWidth`.
    private func fittingFontSize(for text: String, maxWidth: CGFloat,
                                 maxSize: CGFloat, minSize: CGFloat,
                                 weight: UIFont.Weight) -> CGFloat {
        var size = maxSize
        while size > minSize {
            let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            if width <= maxWidth { return size }
            size -= 2
        }
        return minSize
    }

    // MARK: - Sample buffer

    private func wrapInSampleBuffer(_ pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                     imageBuffer: pixelBuffer,
                                                     formatDescriptionOut: &formatDescription)
        guard let formatDescription else { return nil }

        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                 imageBuffer: pixelBuffer,
                                                 formatDescription: formatDescription,
                                                 sampleTiming: &timing,
                                                 sampleBufferOut: &sampleBuffer)
        guard let sampleBuffer else { return nil }

        // Ask the display layer to show this frame right away instead of
        // scheduling it by timestamp.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sampleBuffer
    }
}
