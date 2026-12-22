//
//  CaptureRegion.swift
//  CalcAgent
//
//  The part of the screen CalcAgent reads. Stored as fractions of the
//  screen (0...1) so it works at any resolution, and saved between launches.
//
//  Folder in Xcode: CalcAgent/ScreenCapture/
//  Target membership: CalcAgent
//

import Foundation
import CoreGraphics

nonisolated struct CaptureRegion: Codable, Equatable, Sendable {
    /// Fractions of the screen. Origin at the TOP-left, like the screen.
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let fullScreen = CaptureRegion(x: 0, y: 0, width: 1, height: 1)

    /// Smallest allowed size (5% of the screen in each direction).
    static let minimumSize = 0.05

    var isFullScreen: Bool {
        abs(x) < 0.001 && abs(y) < 0.001 && abs(width - 1) < 0.001 && abs(height - 1) < 0.001
    }

    /// Percentage of the screen covered, for display.
    var percentOfScreen: Int {
        Int((width * height * 100).rounded())
    }

    /// Vision wants the origin at the BOTTOM-left.
    var visionRect: CGRect {
        let safe = clamped()
        return CGRect(x: safe.x, y: 1 - safe.y - safe.height, width: safe.width, height: safe.height)
    }

    // MARK: - Editing helpers (used by the drag handles)

    nonisolated enum Corner: CaseIterable, Identifiable, Sendable {
        case topLeft, topRight, bottomLeft, bottomRight
        var id: Self { self }
    }

    /// Moves the whole box, keeping it on screen.
    func moved(dx: Double, dy: Double) -> CaptureRegion {
        var result = self
        result.x = min(max(x + dx, 0), 1 - width)
        result.y = min(max(y + dy, 0), 1 - height)
        return result
    }

    /// Drags one corner, keeping the opposite corner fixed.
    func resized(corner: Corner, dx: Double, dy: Double) -> CaptureRegion {
        var left = x
        var top = y
        var right = x + width
        var bottom = y + height
        let minSize = CaptureRegion.minimumSize

        switch corner {
        case .topLeft:
            left = min(max(left + dx, 0), right - minSize)
            top = min(max(top + dy, 0), bottom - minSize)
        case .topRight:
            right = max(min(right + dx, 1), left + minSize)
            top = min(max(top + dy, 0), bottom - minSize)
        case .bottomLeft:
            left = min(max(left + dx, 0), right - minSize)
            bottom = max(min(bottom + dy, 1), top + minSize)
        case .bottomRight:
            right = max(min(right + dx, 1), left + minSize)
            bottom = max(min(bottom + dy, 1), top + minSize)
        }
        return CaptureRegion(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Makes sure the box is inside the screen and not too small.
    func clamped() -> CaptureRegion {
        let minSize = CaptureRegion.minimumSize
        let w = min(max(width, minSize), 1)
        let h = min(max(height, minSize), 1)
        let newX = min(max(x, 0), 1 - w)
        let newY = min(max(y, 0), 1 - h)
        return CaptureRegion(x: newX, y: newY, width: w, height: h)
    }
}

/// Saves the region in UserDefaults (only four numbers; no screenshots are stored).
enum CaptureRegionStore {
    private static let key = "CalcAgent.captureRegion"

    static func load() -> CaptureRegion {
        guard let data = UserDefaults.standard.data(forKey: key),
              let region = try? JSONDecoder().decode(CaptureRegion.self, from: data) else {
            return .fullScreen
        }
        return region.clamped()
    }

    static func save(_ region: CaptureRegion) {
        if let data = try? JSONEncoder().encode(region) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
