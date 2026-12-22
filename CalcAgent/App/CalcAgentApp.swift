//
//  CalcAgentApp.swift
//  CalcAgent
//
//  App entry point. Creates the single AppModel and shares it with all views.
//
//  Folder in Xcode: CalcAgent/App/
//  Target membership: CalcAgent
//

import SwiftUI

@main
struct CalcAgentApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Capture is NOT stopped when the app goes to the background.
            if newPhase == .active {
                model.appBecameActive()
            }
        }
    }
}
