//
//  StatusCardView.swift
//  CalcAgent
//
//  The status card: assistant, screen capture, PiP, latest expression and
//  answer, speed, and errors. Green = active, red = error.
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI

struct StatusCardView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusRow(title: "Assistant",
                      value: model.assistantStatus.displayText,
                      color: assistantColor)
            statusRow(title: "Screen capture",
                      value: model.captureManager.state.displayText,
                      color: captureColor)
            statusRow(title: "Floating window",
                      value: model.pipManager.status.displayText,
                      color: pipColor)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Latest expression")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.latestResult?.expression ?? "—")
                    .font(.title2.monospacedDigit().weight(.semibold))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Answer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.latestResult?.answer ?? "—")
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(model.latestResult?.isError == true ? .red : .green)
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
            }

            if let stats = model.stats, model.isRunning {
                Text("\(stats.calculationsPerMinute) calculations/min · OCR \(Int(stats.averageOCRMilliseconds)) ms · \(stats.framesAnalyzed) frames read")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // What the text reader saw last. If a question isn't detected,
                // this shows whether it was read at all, and how.
                Text("Reading: \(stats.recognizedText)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Helpers

    private func statusRow(title: String, value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    private var assistantColor: Color {
        switch model.assistantStatus {
        case .running: return .green
        case .starting, .stopping: return .orange
        case .error: return .red
        case .ready: return .blue
        }
    }

    private var captureColor: Color {
        switch model.captureManager.state {
        case .capturing: return .green
        case .waitingForUser, .stopping: return .orange
        case .failed: return .red
        case .idle: return .gray
        }
    }

    private var pipColor: Color {
        switch model.pipManager.status {
        case .active: return .green
        case .ready: return .blue
        case .initializing: return .orange
        case .unavailable, .failed: return .red
        }
    }

    private var errorText: String? {
        if case .failed(let message) = model.captureManager.state { return "Capture: \(message)" }
        if case .failed(let message) = model.pipManager.status { return "Floating window: \(message)" }
        return nil
    }
}
