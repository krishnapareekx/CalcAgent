//
//  FrameProcessor.swift
//  CalcAgent
//
//  Receives screen frames, analyzes the newest one a few times per second,
//  finds the arithmetic question, waits until it is stable, skips
//  duplicates, calculates the answer and sends the result to the app.
//
//  Folder in Xcode: CalcAgent/ScreenCapture/
//  Target membership: CalcAgent
//
//  Threading: everything runs on `queue`, one serial queue. ScreenCaptureKit
//  delivers frames on the same queue (see CaptureEngine), so no locks are
//  needed. Frames only replace `latestFrame`; a timer decides when to run OCR.
//  This keeps working when the screen is static and the system stops
//  sending new frames.
//

import Foundation
import CoreGraphics
import CoreVideo

/// A finished calculation, sent to the main thread.
nonisolated struct DetectionResult: Identifiable, Sendable, Equatable {
    let id = UUID()
    let expression: String   // e.g. "12 × 8"
    let answer: String       // e.g. "96" or "Can't divide by 0"
    let isError: Bool
    let date: Date
}

/// Performance numbers shown on the home screen.
nonisolated struct ProcessingStats: Sendable, Equatable {
    let framesAnalyzed: Int
    let averageOCRMilliseconds: Double
    let calculationsPerMinute: Int
    /// What OCR read most recently (shortened). Helps when a question isn't detected.
    let recognizedText: String
}

nonisolated final class FrameProcessor: @unchecked Sendable {

    nonisolated struct Settings: Sendable {
        /// Time between two OCR runs (seconds). 0.3 s ≈ 3 analyses per second.
        var analysisInterval: TimeInterval = 0.3
        /// The same expression must be read this many times in a row before it is shown.
        var requiredStableReads = 2
        /// Lines Vision is less sure about than this are ignored.
        var minimumConfidence: Float = 0.4
        /// After this many analyses with no expression, the duplicate filter resets.
        var emptyReadsBeforeReset = 3
    }

    /// The serial queue for frames and analysis. CaptureEngine passes it to SCStream.
    let queue = DispatchQueue(label: "CalcAgent.frames", qos: .userInitiated)

    private let settings: Settings
    private let recognizer: TextRecognizer
    private let results: AsyncStream<DetectionResult>.Continuation
    private let stats: AsyncStream<ProcessingStats>.Continuation

    // All state below: `queue` only.
    private var timer: DispatchSourceTimer?
    private var latestFrame: CVPixelBuffer?
    private var latestFrameIsNew = false

    private var candidateKey: String?
    private var candidateCount = 0
    private var lastAcceptedKey: String?
    private var emptyReadCount = 0

    private var framesAnalyzed = 0
    private var ocrTimeTotal: Double = 0
    private var ocrTimeSamples = 0
    private var lastStatsTime: TimeInterval = 0
    private var acceptedTimes: [TimeInterval] = []
    private var lastLines: [RecognizedLine] = []

    init(settings: Settings = Settings(),
         results: AsyncStream<DetectionResult>.Continuation,
         stats: AsyncStream<ProcessingStats>.Continuation) {
        self.settings = settings
        self.recognizer = TextRecognizer()
        self.results = results
        self.stats = stats
    }

    // MARK: - Control (call from any thread)

    /// Clears old state and starts the analysis timer.
    func startProcessing() {
        queue.async { [self] in
            resetState()
            let newTimer = DispatchSource.makeTimerSource(queue: queue)
            newTimer.schedule(deadline: .now() + settings.analysisInterval,
                              repeating: settings.analysisInterval,
                              leeway: .milliseconds(30))
            newTimer.setEventHandler { [weak self] in
                self?.tick()
            }
            timer?.cancel()
            timer = newTimer
            newTimer.resume()
        }
    }

    /// Limits reading to part of the screen. Can be called at any time.
    func setRegion(_ region: CaptureRegion) {
        queue.async { [self] in
            recognizer.regionOfInterest = region.visionRect
            // Forget the old question; the next read starts fresh.
            candidateKey = nil
            candidateCount = 0
            lastAcceptedKey = nil
            latestFrameIsNew = latestFrame != nil
        }
    }

    /// Stops the timer and releases the last frame.
    func stopProcessing() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            latestFrame = nil
        }
    }

    // MARK: - Frames (called on `queue` by ScreenCaptureKit)

    /// Very cheap: just remember the newest frame.
    func receive(pixelBuffer: CVPixelBuffer) {
        latestFrame = pixelBuffer
        latestFrameIsNew = true
    }

    // MARK: - Analysis (on `queue`)

    private func tick() {
        guard let frame = latestFrame else { return }

        // Analyze if the frame is new, or if a question still needs a
        // confirming second read (the screen may be static).
        let needsConfirmation = candidateKey != nil && candidateCount < settings.requiredStableReads
        guard latestFrameIsNew || needsConfirmation else { return }
        latestFrameIsNew = false

        analyze(frame)
    }

    private func analyze(_ pixelBuffer: CVPixelBuffer) {
        let start = ProcessInfo.processInfo.systemUptime

        // 1. OCR
        let lines: [RecognizedLine]
        do {
            lines = try recognizer.recognize(pixelBuffer: pixelBuffer)
        } catch {
            return   // One failed frame is not worth reporting; the next tick retries.
        }
        let now = ProcessInfo.processInfo.systemUptime
        lastLines = lines
        recordStats(ocrMilliseconds: (now - start) * 1000, now: now)

        // 2. Find the most prominent question (one line or stacked lines)
        guard let expression = ExpressionLocator.bestExpression(
            in: lines, minimumConfidence: settings.minimumConfidence) else {
            candidateKey = nil
            candidateCount = 0
            emptyReadCount += 1
            if emptyReadCount >= settings.emptyReadsBeforeReset {
                lastAcceptedKey = nil   // the screen changed; allow the same question again
            }
            return
        }
        emptyReadCount = 0

        // 3. Stability: the same text must be read in consecutive analyses
        let key = expression.displayText
        if key == candidateKey {
            candidateCount += 1
        } else {
            candidateKey = key
            candidateCount = 1
        }
        guard candidateCount >= settings.requiredStableReads else { return }

        // 4. Duplicate filter: don't recalculate the question already shown
        guard key != lastAcceptedKey else { return }
        lastAcceptedKey = key

        // 5. Calculate
        let result: DetectionResult
        switch CalculatorEngine.evaluate(expression) {
        case .success(let value):
            result = DetectionResult(expression: key, answer: CalculatorEngine.format(value),
                                     isError: false, date: Date())
        case .failure(let error):
            result = DetectionResult(expression: key, answer: error.message,
                                     isError: true, date: Date())
        }
        acceptedTimes.append(now)
        results.yield(result)
    }

    /// "54 | ÷ 6 | TYPE OUT YOUR ANSWER", top to bottom, at most 120 characters.
    private func summary(of lines: [RecognizedLine]) -> String {
        let text = lines
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .map(\.text)
            .joined(separator: " | ")
        if text.isEmpty { return "(no text)" }
        return text.count > 120 ? String(text.prefix(120)) + "…" : text
    }

    private func resetState() {
        latestFrame = nil
        latestFrameIsNew = false
        candidateKey = nil
        candidateCount = 0
        lastAcceptedKey = nil
        emptyReadCount = 0
        framesAnalyzed = 0
        ocrTimeTotal = 0
        ocrTimeSamples = 0
        lastStatsTime = 0
        acceptedTimes = []
        lastLines = []
    }

    /// Sends performance numbers about every 2 seconds (not every frame,
    /// to avoid needless UI refreshes).
    private func recordStats(ocrMilliseconds: Double, now: TimeInterval) {
        framesAnalyzed += 1
        ocrTimeTotal += ocrMilliseconds
        ocrTimeSamples += 1

        guard now - lastStatsTime >= 2 else { return }
        lastStatsTime = now

        acceptedTimes.removeAll { now - $0 > 60 }
        stats.yield(ProcessingStats(
            framesAnalyzed: framesAnalyzed,
            averageOCRMilliseconds: ocrTimeTotal / Double(max(ocrTimeSamples, 1)),
            calculationsPerMinute: acceptedTimes.count,
            recognizedText: summary(of: lastLines)
        ))
        ocrTimeTotal = 0
        ocrTimeSamples = 0
    }
}
