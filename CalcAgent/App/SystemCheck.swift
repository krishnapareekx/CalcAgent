//
//  SystemCheck.swift
//  CalcAgent
//
//  Phase 1 diagnostics. Confirms that the SDK, the device and the project
//  settings support what CalcAgent needs before we write real features.
//
//  Folder in Xcode: CalcAgent/App/
//  Target membership: CalcAgent (app target only)
//

import Foundation
import UIKit
import AVKit             // Picture in Picture
import Vision            // On-device text recognition (OCR)
import ScreenCaptureKit  // Full-screen capture (iOS 27+). If this line fails to
                         // compile, your Xcode/iOS SDK is older than iOS 27.

/// One row in the setup-check list.
struct CheckResult: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let passed: Bool
}

/// Runs every Phase 1 check and returns the results.
enum SystemCheck {

    static func runAll() -> [CheckResult] {
        [
            iOSVersionCheck(),
            screenCaptureKitCheck(),
            pictureInPictureCheck(),
            visionCheck(),
            backgroundModesCheck(),
            usageDescriptionCheck()
        ]
    }

    /// Plain-text version of the results, so you can paste it back to me.
    static func report(for results: [CheckResult]) -> String {
        var lines = ["CalcAgent Phase 1 report"]
        for result in results {
            let mark = result.passed ? "PASS" : "FAIL"
            lines.append("[\(mark)] \(result.title): \(result.detail)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Individual checks

    /// CalcAgent's single-process design needs iOS 27 or later on the iPhone.
    static func iOSVersionCheck() -> CheckResult {
        let version = UIDevice.current.systemVersion
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let passed = major >= 27
        let detail = passed
            ? "iOS \(version)"
            : "iOS \(version). Full-screen capture without an extension needs iOS 27+."
        return CheckResult(title: "iOS version", detail: detail, passed: passed)
    }

    /// Confirms the ScreenCaptureKit picker types exist at runtime.
    static func screenCaptureKitCheck() -> CheckResult {
        if #available(iOS 27.0, *) {
            // Creating a picker configuration has no side effects.
            // It only proves the type is present on this device.
            _ = SCContentSharingPickerConfiguration()
            return CheckResult(
                title: "ScreenCaptureKit",
                detail: "Available. Full-screen capture is supported.",
                passed: true
            )
        } else {
            return CheckResult(
                title: "ScreenCaptureKit",
                detail: "Not available below iOS 27. A ReplayKit broadcast extension would be needed.",
                passed: false
            )
        }
    }

    /// Some devices or settings do not allow Picture in Picture.
    static func pictureInPictureCheck() -> CheckResult {
        let supported = AVPictureInPictureController.isPictureInPictureSupported()
        return CheckResult(
            title: "Picture in Picture",
            detail: supported ? "Supported on this device." : "Not supported on this device.",
            passed: supported
        )
    }

    /// Confirms Vision text recognition works and supports English.
    static func visionCheck() -> CheckResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do {
            let languages = try request.supportedRecognitionLanguages()
            let hasEnglish = languages.contains { $0.hasPrefix("en") }
            return CheckResult(
                title: "Vision text recognition",
                detail: hasEnglish
                    ? "Ready (\(languages.count) languages, English included)."
                    : "Ready, but English was not listed.",
                passed: hasEnglish
            )
        } catch {
            return CheckResult(
                title: "Vision text recognition",
                detail: "Error: \(error.localizedDescription)",
                passed: false
            )
        }
    }

    /// Both background modes must be in Info.plist (UIBackgroundModes):
    /// "audio" lets Picture in Picture work; "screen-capture" keeps
    /// full-screen capture running after you switch to another app.
    static func backgroundModesCheck() -> CheckResult {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        let hasAudio = modes.contains("audio")
        let hasScreenCapture = modes.contains("screen-capture")

        var missing: [String] = []
        if !hasAudio { missing.append("audio") }
        if !hasScreenCapture { missing.append("screen-capture") }

        return CheckResult(
            title: "Background modes",
            detail: missing.isEmpty
                ? "audio and screen-capture are declared."
                : "Missing: \(missing.joined(separator: ", "))",
            passed: missing.isEmpty
        )
    }

    /// The text iOS shows when asking permission to capture the screen.
    static func usageDescriptionCheck() -> CheckResult {
        let text = Bundle.main.object(forInfoDictionaryKey: "NSScreenCaptureUsageDescription") as? String
        let passed = !(text ?? "").isEmpty
        return CheckResult(
            title: "Screen capture permission text",
            detail: passed ? "NSScreenCaptureUsageDescription is set." : "NSScreenCaptureUsageDescription is missing.",
            passed: passed
        )
    }
}
