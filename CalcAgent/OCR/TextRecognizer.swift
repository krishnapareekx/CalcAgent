//
//  TextRecognizer.swift
//  CalcAgent
//
//  Reads text from an image with Apple's Vision framework, on the device.
//  One request object is reused for every frame to avoid extra allocations.
//  An optional region of interest limits reading to part of the screen.
//
//  Folder in Xcode: CalcAgent/OCR/
//  Target membership: CalcAgent
//
//  Not thread-safe on purpose: FrameProcessor calls it from one serial queue.
//

import Foundation
import CoreGraphics
import CoreVideo
@preconcurrency import Vision

nonisolated final class TextRecognizer {

    private let request: VNRecognizeTextRequest

    /// - Parameter fast: `.fast` is quicker but worse with symbols like × and ÷.
    init(fast: Bool = false) {
        request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        // Language correction "fixes" numbers into words. Turn it off.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        // Ignore tiny text (fraction of image height). Speeds things up.
        request.minimumTextHeight = 0.01
    }

    /// Part of the image to read. Normalized (0...1), origin at the BOTTOM-left.
    /// Full image = CGRect(x: 0, y: 0, width: 1, height: 1).
    var regionOfInterest: CGRect {
        get { request.regionOfInterest }
        set { request.regionOfInterest = newValue }
    }

    /// Recognize text in a captured screen frame.
    func recognize(pixelBuffer: CVPixelBuffer) throws -> [RecognizedLine] {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try handler.perform([request])
        return collectLines()
    }

    /// Recognize text in a still image (used for testing with sample screenshots).
    func recognize(cgImage: CGImage) throws -> [RecognizedLine] {
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        try handler.perform([request])
        return collectLines()
    }

    private func collectLines() -> [RecognizedLine] {
        let observations = request.results ?? []
        return observations.compactMap { observation in
            // Keep Vision's top 3 guesses; the others help rescue a misread "÷".
            let guesses = observation.topCandidates(3)
            guard let best = guesses.first else { return nil }
            return RecognizedLine(text: best.string,
                                  confidence: best.confidence,
                                  boundingBox: observation.boundingBox,
                                  alternatives: guesses.dropFirst().map(\.string))
        }
    }
}
