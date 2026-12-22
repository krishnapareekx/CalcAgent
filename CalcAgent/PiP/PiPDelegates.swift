//
//  PiPDelegates.swift
//  CalcAgent
//
//  The two AVKit protocols PiP needs, kept separate from PiPManager so they
//  can safely be called from any thread.
//
//  - PiPPlaybackDelegate: tells PiP the content is live and always playing
//    (no scrubbing, no pause).
//  - PiPControllerDelegateProxy: forwards start/stop/failure events to
//    PiPManager on the main thread.
//
//  Folder in Xcode: CalcAgent/PiP/
//  Target membership: CalcAgent
//

import Foundation
import CoreMedia
@preconcurrency import AVKit

/// Required when PiP's content comes from an AVSampleBufferDisplayLayer.
nonisolated final class PiPPlaybackDelegate: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    setPlaying playing: Bool) {
        // Live content: ignore play/pause taps.
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        // An infinite range means "live": PiP hides the progress bar.
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        // The window was resized. Our frames scale automatically.
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()   // Skipping makes no sense for live content.
    }
}

/// Forwards AVPictureInPictureControllerDelegate callbacks as simple events.
nonisolated final class PiPControllerDelegateProxy: NSObject, AVPictureInPictureControllerDelegate,
                                                    @unchecked Sendable {

    nonisolated enum Event: Sendable {
        case willStart
        case didStart
        case failedToStart(String)
        case willStop
        case didStop
    }

    /// Set once by PiPManager before PiP can start.
    var onEvent: (@Sendable (Event) -> Void)?

    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.willStart)
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.didStart)
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        onEvent?(.failedToStart(error.localizedDescription))
    }

    func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.willStop)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.didStop)
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        // Nothing to restore: the app UI is always ready.
        completionHandler(true)
    }
}
