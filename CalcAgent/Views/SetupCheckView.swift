//
//  SetupCheckView.swift
//  CalcAgent
//
//  The Phase 1 setup-check screen (formerly ContentView). Opened from the
//  "Setup check" link at the bottom of HomeView.
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI
import UIKit

struct SetupCheckView: View {
    @State private var results: [CheckResult] = []
    @State private var copied = false

    private var allPassed: Bool {
        !results.isEmpty && results.allSatisfy { $0.passed }
    }

    var body: some View {
        List {
            Section {
                ForEach(results) { result in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .font(.title3)
                            .foregroundStyle(result.passed ? .green : .red)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title)
                                .font(.headline)
                            Text(result.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Setup check")
            } footer: {
                Text(allPassed
                     ? "Everything CalcAgent needs is in place."
                     : "Fix the red rows, then tap Run checks again.")
            }

            Section {
                Button(copied ? "Copied to clipboard" : "Copy report") {
                    UIPasteboard.general.string = SystemCheck.report(for: results)
                    copied = true
                }
                Button("Run checks again") {
                    results = SystemCheck.runAll()
                    copied = false
                }
            }
        }
        .navigationTitle("Setup check")
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            results = SystemCheck.runAll()
        }
    }
}

#Preview {
    NavigationStack {
        SetupCheckView()
    }
}
