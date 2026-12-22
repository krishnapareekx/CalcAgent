//
//  PiPSourceView.swift
//  CalcAgent
//
//  PiP needs a real display layer inside the app's window. This file
//  provides a UIView whose layer is an AVSampleBufferDisplayLayer, and a
//  SwiftUI wrapper to place it on the home screen (it doubles as a preview).
//
//  Folder in Xcode: CalcAgent/PiP/
//  Target membership: CalcAgent
//

import SwiftUI
import UIKit
import AVFoundation

/// A UIView backed by AVSampleBufferDisplayLayer.
final class SampleBufferDisplayView: UIView {

    override class var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    var displayLayer: AVSampleBufferDisplayLayer {
        // Safe: layerClass above guarantees the type.
        layer as! AVSampleBufferDisplayLayer
    }
}

/// Shows PiPManager's display view in SwiftUI.
/// The same view instance is reused, so PiP's source stays alive.
struct PiPSourceView: UIViewRepresentable {
    let displayView: SampleBufferDisplayView

    func makeUIView(context: Context) -> SampleBufferDisplayView {
        displayView
    }

    func updateUIView(_ uiView: SampleBufferDisplayView, context: Context) {
        // Nothing to update; PiPManager enqueues frames directly.
    }
}
