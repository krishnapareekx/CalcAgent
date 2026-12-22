//
//  AppModel.swift
//  CalcAgent
//
//  Connects everything:
//  ScreenCaptureManager → FrameProcessor (OCR + CalculatorEngine) → AppModel → PiPManager
//  and exposes simple state for the views.
//
//  Folder in Xcode: CalcAgent/App/
//  Target membership: CalcAgent
//

import Foundation
import Observation

@MainActor
@Observable
final class AppModel {

    enum AssistantStatus: Equatable {
        case ready
        case starting
        case running
        case stopping
        case error(String)

        var displayText: String {
            switch self {
            case .ready: return "Ready"
            case .starting: return "Starting…"
            case .running: return "Running"
            case .stopping: return "Stopping…"
            case .error: return "Stopped with an error"
            }
        }
    }

    let captureManager: ScreenCaptureManager
    let pipManager: PiPManager

    private(set) var latestResult: DetectionResult?
    private(set) var history: [DetectionResult] = []
    private(set) var stats: ProcessingStats?

    /// The part of the screen CalcAgent reads (saved between launches).
    private(set) var captureRegion: CaptureRegion

    private let frameProcessor: FrameProcessor
    @ObservationIgnored private var resultsTask: Task<Void, Never>?
    @ObservationIgnored private var statsTask: Task<Void, Never>?

    private let maximumHistory = 20

    init() {
        // Results and stats travel from the background queue to the main
        // thread through AsyncStreams (safe under Swift concurrency rules).
        let (results, resultsContinuation) = AsyncStream.makeStream(
            of: DetectionResult.self, bufferingPolicy: .bufferingNewest(10))
        let (statsStream, statsContinuation) = AsyncStream.makeStream(
            of: ProcessingStats.self, bufferingPolicy: .bufferingNewest(1))

        let processor = FrameProcessor(results: resultsContinuation, stats: statsContinuation)
        frameProcessor = processor

        let savedRegion = CaptureRegionStore.load()
        captureRegion = savedRegion
        processor.setRegion(savedRegion)

        captureManager = ScreenCaptureManager(frameProcessor: processor)
        pipManager = PiPManager()

        captureManager.onCaptureStarted = { [weak self] in
            self?.pipManager.startAutomaticallyWhenReady()
        }

        resultsTask = Task { [weak self] in
            for await result in results {
                self?.handle(result)
            }
        }
        statsTask = Task { [weak self] in
            for await newStats in statsStream {
                self?.stats = newStats
            }
        }
    }

    // MARK: - Derived state for the UI

    var assistantStatus: AssistantStatus {
        switch captureManager.state {
        case .idle: return .ready
        case .waitingForUser: return .starting
        case .capturing: return .running
        case .stopping: return .stopping
        case .failed(let message): return .error(message)
        }
    }

    var isRunning: Bool {
        switch captureManager.state {
        case .waitingForUser, .capturing, .stopping: return true
        case .idle, .failed: return false
        }
    }

    // MARK: - Actions

    /// Call when the home screen appears: prepares PiP early so it is ready in time.
    func prepare() {
        pipManager.setUp()
    }

    func startAssistant() {
        pipManager.setUp()
        latestResult = nil
        pipManager.showWaiting()
        captureManager.start()
    }

    func stopAssistant() {
        captureManager.stop()
        pipManager.stop()
    }

    func appBecameActive() {
        pipManager.appBecameActive()
    }

    /// Saves a new capture area and applies it immediately (even while running).
    func setCaptureRegion(_ region: CaptureRegion) {
        let safe = region.clamped()
        captureRegion = safe
        CaptureRegionStore.save(safe)
        frameProcessor.setRegion(safe)
    }

    // MARK: - Private

    private func handle(_ result: DetectionResult) {
        latestResult = result
        history.insert(result, at: 0)
        if history.count > maximumHistory {
            history.removeLast(history.count - maximumHistory)
        }
        pipManager.show(expression: result.expression, answer: result.answer, isError: result.isError)
    }
}
