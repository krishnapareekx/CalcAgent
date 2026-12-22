//
//  ScreenCaptureManager.swift
//  CalcAgent
//
//  Full-screen capture with ScreenCaptureKit (iOS 27+).
//  - ScreenCaptureManager (main thread): status for the UI, start/stop.
//  - CaptureEngine (background): talks to the system picker and SCStream,
//    and hands each frame to FrameProcessor.
//
//  Folder in Xcode: CalcAgent/ScreenCapture/
//  Target membership: CalcAgent
//
//  Info.plist requirements (set in Phase 1):
//    UIBackgroundModes contains "screen-capture"   (capture keeps running in other apps)
//    NSScreenCaptureUsageDescription               (permission text)
//

import Foundation
import Observation
import CoreMedia
@preconcurrency import ScreenCaptureKit

// MARK: - Main-thread manager

@MainActor
@Observable
final class ScreenCaptureManager {

    enum State: Equatable {
        case idle
        case waitingForUser      // the system picker is on screen
        case capturing
        case stopping
        case failed(String)

        var displayText: String {
            switch self {
            case .idle: return "Not capturing"
            case .waitingForUser: return "Waiting for you to choose the screen…"
            case .capturing: return "Capturing entire screen"
            case .stopping: return "Stopping…"
            case .failed(let message): return "Stopped: \(message)"
            }
        }
    }

    private(set) var state: State = .idle

    /// Called once each time capture actually starts (used to launch PiP).
    @ObservationIgnored var onCaptureStarted: (@MainActor () -> Void)?

    private let engine: CaptureEngine
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    init(frameProcessor: FrameProcessor) {
        let (events, continuation) = AsyncStream.makeStream(of: CaptureEngine.Event.self)
        engine = CaptureEngine(frameProcessor: frameProcessor, events: continuation)

        // Receive engine events on the main thread.
        eventTask = Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        }
    }

    /// Shows Apple's screen-sharing picker. Capture starts after the user
    /// chooses the entire screen.
    func start() {
        switch state {
        case .waitingForUser, .capturing, .stopping:
            return
        case .idle, .failed:
            break
        }
        state = .waitingForUser
        engine.presentPicker()
    }

    /// Stops capture. Safe to call at any time.
    func stop() {
        switch state {
        case .capturing, .waitingForUser:
            break
        case .stopping:
            return
        case .idle, .failed:
            state = .idle
            return
        }
        state = .stopping
        let engine = self.engine
        Task {
            await engine.stopCapture(reason: nil)
        }
    }

    private func handle(_ event: CaptureEngine.Event) {
        switch event {
        case .captureStarted:
            state = .capturing
            onCaptureStarted?()
        case .captureStopped(let errorMessage):
            if let errorMessage {
                state = .failed(errorMessage)
            } else {
                state = .idle
            }
        case .pickerCancelled:
            if state == .waitingForUser { state = .idle }
        case .pickerFailed(let message):
            state = .failed(message)
        }
    }
}

// MARK: - Background capture engine

/// Not tied to the main thread. ScreenCaptureKit may call the observer and
/// stream callbacks on any thread; frames arrive on `frameProcessor.queue`.
nonisolated final class CaptureEngine: NSObject, @unchecked Sendable {

    nonisolated enum Event: Sendable {
        case captureStarted
        case captureStopped(String?)   // nil = stopped normally
        case pickerCancelled
        case pickerFailed(String)
    }

    private let frameProcessor: FrameProcessor
    private let events: AsyncStream<Event>.Continuation

    private let lock = NSLock()
    private var stream: SCStream?
    private var observerAdded = false

    init(frameProcessor: FrameProcessor, events: AsyncStream<Event>.Continuation) {
        self.frameProcessor = frameProcessor
        self.events = events
        super.init()
    }

    /// Must be called on the main thread (UI).
    func presentPicker() {
        let picker = SCContentSharingPicker.shared

        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false   // CalcAgent never needs audio
        picker.defaultConfiguration = configuration

        let needsObserver = lock.withLock { () -> Bool in
            defer { observerAdded = true }
            return !observerAdded
        }
        if needsObserver {
            picker.add(self)
        }

        picker.isActive = true
        picker.present()   // full display (not presentForCurrentApplication)
    }

    /// Stops the current stream, if any.
    func stopCapture(reason: String?) async {
        let current = lock.withLock { () -> SCStream? in
            let s = stream
            stream = nil
            return s
        }
        if let current {
            try? await current.stopCapture()
        }
        frameProcessor.stopProcessing()
        events.yield(.captureStopped(reason))
    }

    /// Builds a fresh stream for the filter the user chose.
    private func startStream(with filter: SCContentFilter) async {
        // Tear down any previous stream first (Apple's sample does the same).
        let previous = lock.withLock { () -> SCStream? in
            let s = stream
            stream = nil
            return s
        }
        if let previous {
            try? await previous.stopCapture()
        }

        // Clears old results and starts the analysis timer.
        frameProcessor.startProcessing()

        // Default configuration. FrameProcessor only keeps the newest frame and
        // analyzes ~3 per second, so extra frames are dropped cheaply.
        // (Phase 7 can tune SCStreamConfiguration after checking the SDK.)
        let configuration = SCStreamConfiguration()
        let newStream = SCStream(filter: filter, configuration: configuration, delegate: self)

        do {
            // Frames arrive on FrameProcessor's own serial queue.
            try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frameProcessor.queue)
            try await newStream.startCapture()
            lock.withLock { stream = newStream }
            events.yield(.captureStarted)
        } catch {
            frameProcessor.stopProcessing()
            events.yield(.captureStopped(error.localizedDescription))
        }
    }
}

// MARK: Picker observer

extension CaptureEngine: SCContentSharingPickerObserver {

    func contentSharingPicker(_ picker: SCContentSharingPicker,
                              didUpdateWith filter: SCContentFilter,
                              for stream: SCStream?) {
        Task {
            await startStream(with: filter)
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        if stream != nil {
            // The user ended an active share from the system UI.
            Task { await stopCapture(reason: nil) }
        } else {
            events.yield(.pickerCancelled)
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        events.yield(.pickerFailed(error.localizedDescription))
    }
}

// MARK: Stream output and delegate

extension CaptureEngine: SCStreamOutput, SCStreamDelegate {

    func stream(_ stream: SCStream,
                didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = sampleBuffer.imageBuffer else {
            return   // e.g. "idle" frames when nothing on screen changed carry no image
        }
        // This runs on frameProcessor.queue, so receive(pixelBuffer:) is safe.
        frameProcessor.receive(pixelBuffer: pixelBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock {
            if self.stream === stream { self.stream = nil }
        }
        frameProcessor.stopProcessing()
        events.yield(.captureStopped(error.localizedDescription))
    }
}
