//
//  HomeView.swift
//  CalcAgent
//
//  Main screen: header, status card, start/stop button, PiP preview and
//  recent results.
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                StatusCardView()
                mainButton
                captureAreaCard
                pipCard
                recentResults
                NavigationLink("Setup check") {
                    SetupCheckView()
                }
                .font(.footnote)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.prepare()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 8) {
            // "Logo" lives in Assets.xcassets (same artwork as the app icon).
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)

            Text("CalcAgent")
                .font(.largeTitle.bold())
            Text("LIVE ARITHMETIC ASSISTANT")
                .font(.caption.weight(.semibold))
                .tracking(2)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    // MARK: - Main button

    private var mainButton: some View {
        Button {
            if model.isRunning {
                model.stopAssistant()
            } else {
                model.startAssistant()
            }
        } label: {
            Label(model.isRunning ? "STOP ASSISTANT" : "START LIVE ASSISTANT",
                  systemImage: model.isRunning ? "stop.fill" : "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .buttonStyle(.borderedProminent)
        .tint(model.isRunning ? .red : .blue)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Capture area

    private var captureAreaCard: some View {
        NavigationLink {
            CaptureRegionView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "viewfinder")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Capture area")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(model.captureRegion.isFullScreen
                         ? "Full screen"
                         : "Custom area · \(model.captureRegion.percentOfScreen)% of the screen")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Adjust")
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - PiP preview

    private var pipCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Floating window")
                .font(.headline)

            // This view is PiP's video source. It must stay in the window.
            PiPSourceView(displayView: model.pipManager.displayView)
                .aspectRatio(2, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack {
                if model.pipManager.isActive {
                    Button("Hide floating window", role: .destructive) {
                        model.pipManager.stop()
                    }
                } else {
                    Button("Show floating window") {
                        model.pipManager.startFromButton()
                    }
                    .disabled(!model.pipManager.isPossible)
                }
                Spacer()
            }
            .font(.subheadline.weight(.semibold))

            Text("Tip: after starting, switch to the other app. iOS keeps the window on top.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Recent results

    @ViewBuilder
    private var recentResults: some View {
        if !model.history.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Recent")
                    .font(.headline)
                ForEach(model.history) { result in
                    ResultRowView(result: result)
                    if result.id != model.history.last?.id {
                        Divider()
                    }
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

#Preview {
    NavigationStack {
        HomeView()
    }
    .environment(AppModel())
}
