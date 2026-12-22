//
//  PiPManager.swift
//  CalcAgent
//
//  Owns the Picture-in-Picture controller and its video source.
//  - Draws a valid first frame BEFORE creating the controller.
//  - Watches isPictureInPicturePossible (readiness).
//  - Starts PiP once automatically when capture begins (only while
//    CalcAgent is on screen; iOS does not allow starting it from the background).
//  - Also lets iOS start PiP automatically when you leave the app.
//  - Never retries automatically after a failure; the user can tap again.
//
//  Folder in Xcode: CalcAgent/PiP/
//  Target membership: CalcAgent
//
//  Requirements: Background Modes → "Audio, AirPlay, and Picture in Picture".
//

import UIKit
import Observation
import CoreMedia
@preconcurrency import AVFoundation
@preconcurrency import AVKit

@MainActor
@Observable
final class PiPManager {

    enum Status: Equatable {
        case initializing
        case ready
        case active
        case unavailable(String)
        case failed(String)

        var displayText: String {
            switch self {
            case .initializing: return "PiP initializing"
            case .ready: return "PiP ready"
            case .active: return "PiP active"
            case .unavailable(let reason): return "PiP unavailable: \(reason)"
            case .failed(let reason): return "PiP failed: \(reason)"
            }
        }
    }

    private(set) var status: Status = .initializing
    private(set) var isPossible = false
    var isActive: Bool { status == .active }

    /// The view that hosts PiP's source layer. Shown on the home screen.
    let displayView = SampleBufferDisplayView()

    @ObservationIgnored private var controller: AVPictureInPictureController?
    private let playbackDelegate = PiPPlaybackDelegate()
    private let controllerDelegate = PiPControllerDelegateProxy()
    @ObservationIgnored private var possibleObservation: NSKeyValueObservation?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var keepAliveTimer: Timer?
    private let renderer = PiPFrameRenderer()

    @ObservationIgnored private var content = PiPContent.waiting
    @ObservationIgnored private var wantsAutoStart = false
    @ObservationIgnored private var autoStartFailed = false

    // MARK: - Setup

    /// Safe to call many times; only the first call does work.
    func setUp() {
        guard controller == nil else { return }

        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            status = .unavailable("not supported on this device")
            return
        }

        do {
            try configureAudioSession()
        } catch {
            status = .failed("audio session: \(error.localizedDescription)")
            return
        }

        displayView.displayLayer.videoGravity = .resizeAspect
        displayView.backgroundColor = .black

        // 1. A valid frame must exist before PiP starts.
        enqueueCurrentFrame()

        // 2. Create the controller with a sample-buffer content source.
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayView.displayLayer,
            playbackDelegate: playbackDelegate
        )
        let newController: AVPictureInPictureController? = AVPictureInPictureController(contentSource: source)
        guard let newController else {
            status = .failed("could not create the PiP controller")
            return
        }

        controllerDelegate.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        newController.delegate = controllerDelegate
        // Let iOS open PiP by itself when the user leaves CalcAgent.
        newController.canStartPictureInPictureAutomaticallyFromInline = true
        controller = newController

        // 3. Watch readiness.
        possibleObservation = newController.observe(\.isPictureInPicturePossible,
                                                    options: [.initial, .new]) { [weak self] _, change in
            let possible = change.newValue ?? false
            Task { @MainActor in self?.possibleChanged(possible) }
        }

        // 4. Re-send the current frame every second so PiP always has a fresh one.
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.enqueueCurrentFrame() }
        }

        // 5. Phone calls etc. interrupt the audio session; reactivate afterwards.
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in self?.handleInterruption(rawType: rawType) }
        }
    }

    // MARK: - Public controls

    /// Called when screen capture starts. Tries to open PiP once.
    func startAutomaticallyWhenReady() {
        wantsAutoStart = true
        autoStartFailed = false
        attemptStart(userInitiated: false)
    }

    /// "Show floating window" button.
    func startFromButton() {
        attemptStart(userInitiated: true)
    }

    func stop() {
        wantsAutoStart = false
        if let controller, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
    }

    /// Call when the app returns to the foreground.
    func appBecameActive() {
        if wantsAutoStart { attemptStart(userInitiated: false) }
    }

    /// Updates the floating window. Does nothing if the content is unchanged.
    func show(expression: String, answer: String, isError: Bool) {
        let newContent = PiPContent(expression: expression, answer: answer, isError: isError)
        guard newContent != content else { return }
        content = newContent
        enqueueCurrentFrame()
    }

    /// Back to "Waiting for a question…".
    func showWaiting() {
        guard content != .waiting else { return }
        content = .waiting
        enqueueCurrentFrame()
    }

    // MARK: - Private

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .playback is required for PiP. .mixWithOthers avoids stopping the
        // other app's sound. If PiP refuses to start on your device, this
        // option is the first thing we will test without (Phase 5).
        try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try session.setActive(true)
    }

    private func attemptStart(userInitiated: Bool) {
        guard let controller else {
            if case .unavailable = status { return }
            status = .failed("not set up yet")
            return
        }
        if controller.isPictureInPictureActive { return }

        // Rule: no automatic retry after a failure.
        if !userInitiated && autoStartFailed { return }

        // iOS only starts PiP while the app is on screen. If we're in the
        // background, wait; iOS's own auto-start covers leaving the app.
        guard UIApplication.shared.applicationState == .active else {
            wantsAutoStart = true
            return
        }

        // Not ready yet: possibleChanged(_:) will call us again.
        guard controller.isPictureInPicturePossible else {
            wantsAutoStart = true
            return
        }

        wantsAutoStart = false
        controller.startPictureInPicture()
    }

    private func possibleChanged(_ possible: Bool) {
        isPossible = possible
        switch status {
        case .initializing, .ready:
            status = possible ? .ready : .initializing
        default:
            break
        }
        if possible && wantsAutoStart {
            attemptStart(userInitiated: false)
        }
    }

    private func handle(_ event: PiPControllerDelegateProxy.Event) {
        switch event {
        case .willStart, .willStop:
            break
        case .didStart:
            status = .active
        case .failedToStart(let message):
            autoStartFailed = true
            wantsAutoStart = false
            status = .failed(message)
        case .didStop:
            // The user closed the window, or we stopped it. Don't reopen it.
            wantsAutoStart = false
            status = isPossible ? .ready : .initializing
        }
    }

    private func handleInterruption(rawType: UInt?) {
        guard let rawType,
              let type = AVAudioSession.InterruptionType(rawValue: rawType),
              type == .ended else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func enqueueCurrentFrame() {
        guard let sampleBuffer = renderer.makeSampleBuffer(for: content) else { return }
        let videoRenderer = displayView.displayLayer.sampleBufferRenderer
        if videoRenderer.status == .failed {
            videoRenderer.flush()   // recover from a failed state (e.g. after an interruption)
        }
        videoRenderer.enqueue(sampleBuffer)
    }
}
