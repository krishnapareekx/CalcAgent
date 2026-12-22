//
//  CaptureRegionView.swift
//  CalcAgent
//
//  Lets you choose which part of the screen CalcAgent reads.
//  1. Take a screenshot of the other app (side button + volume up).
//  2. Pick it here.
//  3. Drag the green box over the question; drag the corners to resize.
//  Reading less of the screen is faster and ignores keypads, scores and
//  the floating window. The screenshot is only shown here; it is not saved.
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI
import PhotosUI
import UIKit

struct CaptureRegionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var region: CaptureRegion = .fullScreen
    @State private var pickerItem: PhotosPickerItem?
    @State private var screenshot: UIImage?
    @State private var loadError: String?
    @State private var didLoadSavedRegion = false

    /// Typical iPhone screen shape, used when there's no screenshot yet.
    private let defaultAspectRatio: CGFloat = 1179.0 / 2556.0

    private var aspectRatio: CGFloat {
        guard let screenshot, screenshot.size.height > 0 else { return defaultAspectRatio }
        return screenshot.size.width / screenshot.size.height
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(screenshot == nil
                 ? "Pick a screenshot of the other app, then drag the green box over the question."
                 : "Drag the box over the question. Drag a corner to resize.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            GeometryReader { geometry in
                let size = fittedSize(in: geometry.size)
                ZStack {
                    screenBackground
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .overlay(Rectangle().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                    // Not clipped, so corner handles stay fully touchable at the edges.
                    RegionSelectionOverlay(region: $region, canvasSize: size)
                }
                .frame(width: size.width, height: size.height)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }

            if let loadError {
                Text(loadError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Text(region.isFullScreen ? "Reading: full screen" : "Reading: \(region.percentOfScreen)% of the screen")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)

            controls
        }
        .padding(.vertical, 12)
        .navigationTitle("Capture area")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    model.setCaptureRegion(region)
                    dismiss()
                }
                .bold()
            }
        }
        .onAppear {
            if !didLoadSavedRegion {
                region = model.captureRegion
                didLoadSavedRegion = true
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            Task { await loadScreenshot(from: newItem) }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private var screenBackground: some View {
        if let screenshot {
            Image(uiImage: screenshot)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color(.secondarySystemBackground)
                VStack(spacing: 8) {
                    Image(systemName: "iphone")
                        .font(.system(size: 40))
                    Text("No screenshot")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(screenshot == nil ? "Choose screenshot" : "Change screenshot",
                      systemImage: "photo")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)

            Button {
                region = .fullScreen
            } label: {
                Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
    }

    // MARK: - Helpers

    /// Largest size with the screen's shape that fits in `available`.
    private func fittedSize(in available: CGSize) -> CGSize {
        guard available.width > 0, available.height > 0 else { return .zero }
        let widthIfFullHeight = available.height * aspectRatio
        if widthIfFullHeight <= available.width {
            return CGSize(width: widthIfFullHeight, height: available.height)
        } else {
            return CGSize(width: available.width, height: available.width / aspectRatio)
        }
    }

    private func loadScreenshot(from item: PhotosPickerItem?) async {
        guard let item else { return }
        loadError = nil
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                screenshot = image
            } else {
                loadError = "Couldn't open that image."
            }
        } catch {
            loadError = "Couldn't open that image: \(error.localizedDescription)"
        }
    }
}

// MARK: - The draggable box

/// Dims everything outside the box. Drag inside the box to move it;
/// drag a corner handle to resize it.
struct RegionSelectionOverlay: View {
    @Binding var region: CaptureRegion
    let canvasSize: CGSize

    /// The region when the current drag began.
    @State private var dragStartRegion: CaptureRegion?

    private var boxRect: CGRect {
        CGRect(x: region.x * canvasSize.width,
               y: region.y * canvasSize.height,
               width: region.width * canvasSize.width,
               height: region.height * canvasSize.height)
    }

    var body: some View {
        ZStack {
            // Darken outside the box ("even-odd" fill cuts the box out).
            Path { path in
                path.addRect(CGRect(origin: .zero, size: canvasSize))
                path.addRect(boxRect)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // The box itself: drag to move.
            Rectangle()
                .fill(Color.white.opacity(0.001))   // invisible, but touchable
                .overlay(Rectangle().stroke(Color.green, lineWidth: 2))
                .frame(width: boxRect.width, height: boxRect.height)
                .position(x: boxRect.midX, y: boxRect.midY)
                .gesture(moveGesture)

            // Corner handles: drag to resize.
            ForEach(CaptureRegion.Corner.allCases) { corner in
                handle(for: corner)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStartRegion ?? region
                if dragStartRegion == nil { dragStartRegion = region }
                region = start.moved(dx: value.translation.width / canvasSize.width,
                                     dy: value.translation.height / canvasSize.height)
            }
            .onEnded { _ in
                dragStartRegion = nil
            }
    }

    private func handle(for corner: CaptureRegion.Corner) -> some View {
        let point: CGPoint
        switch corner {
        case .topLeft: point = CGPoint(x: boxRect.minX, y: boxRect.minY)
        case .topRight: point = CGPoint(x: boxRect.maxX, y: boxRect.minY)
        case .bottomLeft: point = CGPoint(x: boxRect.minX, y: boxRect.maxY)
        case .bottomRight: point = CGPoint(x: boxRect.maxX, y: boxRect.maxY)
        }

        return Circle()
            .fill(Color.green)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .frame(width: 22, height: 22)
            .frame(width: 44, height: 44)        // bigger touch area
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStartRegion ?? region
                        if dragStartRegion == nil { dragStartRegion = region }
                        region = start.resized(corner: corner,
                                               dx: value.translation.width / canvasSize.width,
                                               dy: value.translation.height / canvasSize.height)
                    }
                    .onEnded { _ in
                        dragStartRegion = nil
                    }
            )
    }
}

#Preview {
    NavigationStack {
        CaptureRegionView()
    }
    .environment(AppModel())
}
