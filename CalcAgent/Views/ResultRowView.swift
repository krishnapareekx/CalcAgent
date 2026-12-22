//
//  ResultRowView.swift
//  CalcAgent
//
//  One line in the "Recent" list, e.g. "12 × 8 = 96    21:40:12".
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI

struct ResultRowView: View {
    let result: DetectionResult

    var body: some View {
        HStack {
            // Shown as a solved equation so CalcAgent never re-reads it as a question.
            HStack(spacing: 0) {
                Text("\(result.expression) = ")
                    .foregroundStyle(.primary)
                Text(result.isError ? "Error" : result.answer)
                    .foregroundStyle(result.isError ? .red : .green)
                    .bold()
            }

            Spacer()

            Text(result.date, style: .time)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .font(.body.monospacedDigit())
        .padding(.vertical, 2)
    }
}

#Preview {
    ResultRowView(result: DetectionResult(expression: "12 × 8", answer: "96", isError: false, date: Date()))
        .padding()
}
